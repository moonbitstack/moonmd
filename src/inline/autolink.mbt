// Links written bare: `http://example.com`, `www.example.com` and
// `someone@example.com`. The first two are recognised while scanning, the last
// one by a pass over the text nodes once emphasis has been settled, because an
// address is not introduced by any character of its own.

///|
/// Whether a character may appear in a host name.
fn is_valid_hostchar(c : Char) -> Bool {
  !@text.is_unicode_space(c) && !@text.is_unicode_punctuation_only(c)
}

///|
/// How much of the text from `start` is a host name, counting the segments and
/// refusing a host whose last two segments hold an underscore.
fn check_domain(
  text : StringView,
  start : Int32,
  size : Int32,
  allow_short : Bool,
) -> Int32 {
  let mut i = 1
  let mut segments = 0
  let mut underscore_before = 0
  let mut underscore_last = 0
  while i + 1 < size {
    if @text.cu(text, start + i) == 0x5C && i + 2 < size {
      i = i + 1
    }
    let c = @text.cu(text, start + i)
    if c == 0x5F {
      underscore_last = underscore_last + 1
    } else if c == 0x2E {
      underscore_before = underscore_last
      underscore_last = 0
      segments = segments + 1
    } else if !is_valid_hostchar(@text.char_at(text, start + i)) && c != 0x2D {
      break
    }
    i = i + 1
  }
  if (underscore_before > 0 || underscore_last > 0) && segments <= 10 {
    return 0
  }
  if allow_short {
    i
  } else if segments > 0 {
    i
  } else {
    0
  }
}

///|
/// Cut the trailing punctuation a sentence leaves on a bare link, keeping the
/// parentheses balanced.
fn autolink_delim(text : StringView, start : Int32, limit : Int32) -> Int32 {
  let mut link_end = limit
  let mut opening = 0
  let mut closing = 0
  let mut i = 0
  while i < link_end {
    let c = @text.cu(text, start + i)
    if c == 0x3C {
      link_end = i
      break
    } else if c == 0x28 {
      opening = opening + 1
    } else if c == 0x29 {
      closing = closing + 1
    }
    i = i + 1
  }
  while link_end > 0 {
    let c = @text.cu(text, start + link_end - 1)
    if c == 0x29 {
      if closing <= opening {
        return link_end
      }
      closing = closing - 1
      link_end = link_end - 1
    } else if c == 0x3F ||
      c == 0x21 ||
      c == 0x2E ||
      c == 0x2C ||
      c == 0x3A ||
      c == 0x2A ||
      c == 0x5F ||
      c == 0x7E ||
      c == 0x27 ||
      c == 0x22 {
      link_end = link_end - 1
    } else if c == 0x3B {
      let mut candidate = link_end - 2
      while candidate > 0 && @text.is_alpha(@text.cu(text, start + candidate)) {
        candidate = candidate - 1
      }
      if candidate < link_end - 2 && @text.cu(text, start + candidate) == 0x26 {
        link_end = candidate
      } else {
        link_end = link_end - 1
      }
    } else {
      return link_end
    }
  }
  link_end
}

///|
/// `http://`, `https://` or `ftp://` right before the `:` being looked at.
fn is_safe_scheme(text : StringView, from : Int32, to : Int32) -> Bool {
  let length = to - from
  for scheme in ["http://", "https://", "ftp://"] {
    let scheme_view : StringView = scheme[:]
    if length == scheme_view.length() &&
      text.clamped_view(start=from, end=to).equal_ignore_ascii_case(scheme_view) {
      return is_valid_hostchar(@text.char_at(text, to))
    }
  }
  false
}

///|
/// Recognise `scheme://host` starting at the `:` under the cursor.
fn Subject::try_url_autolink(self : Subject) -> Bool {
  let n = self.input.length()
  if self.pos + 3 > n ||
    self.peek(self.pos + 1) != 0x2F ||
    self.peek(self.pos + 2) != 0x2F {
    return false
  }
  let text = self.input[:]
  let mut rewind = 0
  while rewind < self.pos && @text.is_alpha(self.peek(self.pos - rewind - 1)) {
    rewind = rewind + 1
  }
  let start = self.pos - rewind
  if !is_safe_scheme(text, start, self.pos + 3) {
    return false
  }
  let domain = check_domain(text, self.pos + 3, n - (self.pos + 3), true)
  if domain == 0 {
    return false
  }
  let mut link_end = 3 + domain
  while self.pos + link_end < n &&
        !@text.is_unicode_space(@text.char_at(text, self.pos + link_end)) &&
        @text.cu(text, self.pos + link_end) != 0x3C {
    link_end = link_end + 1
  }
  link_end = autolink_delim(text, self.pos, link_end)
  if link_end == 0 {
    return false
  }
  let destination = text
    .clamped_view(start~, end=self.pos + link_end)
    .to_owned()
  self.unput(rewind)
  let link = self.tree.make(LinkNode, destination, destination.length(), "")
  self.tree.append_child(self.root, link)
  let label = self.tree.make(TextNode, destination, destination.length(), "")
  self.tree.append_child(link, label)
  self.pos = self.pos + link_end
  true
}

///|
/// Recognise `www.host` starting at the `w` under the cursor.
fn Subject::try_www_autolink(self : Subject) -> Bool {
  let n = self.input.length()
  if self.pos > 0 {
    let before = @text.char_before(self.input[:], self.pos)
    if !"*_~("[:].contains_char(before) && !@text.is_unicode_space(before) {
      return false
    }
  }
  if n - self.pos < 4 {
    return false
  }
  let text = self.input[:]
  if !text
    .clamped_view(start=self.pos, end=self.pos + 4)
    .equal_ignore_ascii_case("www."[:]) {
    return false
  }
  let domain = check_domain(text, self.pos, n - self.pos, false)
  if domain == 0 {
    return false
  }
  let mut link_end = domain
  while self.pos + link_end < n &&
        !@text.is_unicode_space(@text.char_at(text, self.pos + link_end)) &&
        @text.cu(text, self.pos + link_end) != 0x3C {
    link_end = link_end + 1
  }
  link_end = autolink_delim(text, self.pos, link_end)
  if link_end == 0 {
    return false
  }
  let written = text
    .clamped_view(start=self.pos, end=self.pos + link_end)
    .to_owned()
  let destination = "http://" + written
  let link = self.tree.make(LinkNode, destination, destination.length(), "")
  self.tree.append_child(self.root, link)
  let label = self.tree.make(TextNode, written, written.length(), "")
  self.tree.append_child(link, label)
  self.pos = self.pos + link_end
  true
}

///|
/// Take `count` characters back out of the text already written, which is what
/// a scheme recognised late needs.
fn Subject::unput(self : Subject, count : Int32) -> Unit {
  let mut remaining = count
  while remaining > 0 {
    let last = self.tree.nodes[self.root].last_child
    if last < 0 || self.tree.nodes[last].kind != TextNode {
      return
    }
    let length = self.tree.nodes[last].text_len
    if length <= remaining {
      remaining = remaining - length
      self.tree.detach(last)
    } else {
      self.tree.nodes[last].text_len = length - remaining
      remaining = 0
    }
  }
}

///|
/// Merge the runs of text that ended up next to each other, so that the email
/// pass and the reader both see whole words.
