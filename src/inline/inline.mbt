// The inline phase's main loop and the handlers for the constructs that are
// not emphasis: line breaks, code spans, backslashes, entities, raw HTML,
// autolinks, brackets and links.

///|
/// Parse the text of a leaf block into inlines.
pub fn parse_inlines(
  text : String,
  refs : Map[String, Reference],
  flavor : @ast.Flavor,
  rules? : @rule.RuleSet,
) -> Array[@ast.Inline] {
  let input = rtrim_string(text)
  let subject = Subject::new(input, refs, flavor, rules?)
  while !subject.eof() {
    subject.parse_inline()
  }
  subject.process_emphasis(0)
  while subject.last_delim >= 0 {
    subject.remove_delimiter(subject.last_delim)
  }
  subject.last_bracket = -1
  consolidate_text(subject.tree, subject.root)
  if flavor.autolinks {
    subject.postprocess_emails(subject.root)
  }
  materialize_inlines(subject.tree, subject.root, flavor)
}

///|
/// Drop the whitespace at the end, which belongs to no inline.
fn rtrim_string(text : String) -> String {
  let mut n = text.length()
  while n > 0 {
    let c = @text.cu(text[:], n - 1)
    if c == 0x20 ||
      c == 0x09 ||
      c == 0x0A ||
      c == 0x0D ||
      c == 0x0B ||
      c == 0x0C {
      n = n - 1
    } else {
      break
    }
  }
  text.clamped_view(start=0, end=n).to_owned()
}

///|
/// Drop the spaces and tabs at the end of a run of text.
fn rtrim_view(text : StringView) -> StringView {
  let mut n = text.length()
  while n > 0 {
    let c = @text.cu(text, n - 1)
    if c == 0x20 || c == 0x09 {
      n = n - 1
    } else {
      break
    }
  }
  text.clamped_view(start=0, end=n)
}

///|
/// One step of the loop: look at the character at the cursor and handle it.
fn Subject::parse_inline(self : Subject) -> Unit {
  match self.rules {
    Some(r) =>
      match r.try_inline(self.input[:], self.pos, self.flavor) {
        Some((inl, consumed)) if consumed > 0 => {
          self.append_custom_inline(inl)
          self.pos = self.pos + consumed
          return
        }
        _ => ()
      }
    None => ()
  }
  let c = self.peek(self.pos)
  match c {
    0x0A | 0x0D => self.handle_newline()
    0x60 => self.handle_backticks()
    0x5C => self.handle_backslash()
    0x26 => self.handle_entity()
    0x3C => self.handle_pointy_brace()
    0x2A | 0x5F => self.handle_delim(c)
    0x24 =>
      if self.flavor.math {
        match @ext.try_math_inline(self.input[:], self.pos) {
          Some((tex, consumed)) => {
            let node = self.tree.make(MathNode, tex, tex.length(), "")
            self.tree.append_child(self.root, node)
            self.pos = self.pos + consumed
          }
          None => {
            self.pos = self.pos + 1
            let _ = self.add_text("$")
          }
        }
      } else {
        self.handle_plain()
      }
    0x5B => {
      self.pos = self.pos + 1
      let node = self.add_text("[")
      self.push_bracket(false, node)
    }
    0x5D => self.handle_close_bracket()
    0x21 => {
      self.pos = self.pos + 1
      // A `!` followed by `[^` opens a footnote reference, not an image: the
      // exclamation mark is then ordinary text.
      if self.peek(self.pos) == 0x5B &&
        !(self.flavor.footnotes && self.peek(self.pos + 1) == 0x5E) {
        self.pos = self.pos + 1
        let node = self.add_text("![")
        self.push_bracket(true, node)
      } else {
        let _ = self.add_text("!")
      }
    }
    0x7E =>
      if self.flavor.strikethrough {
        self.handle_strike()
      } else {
        self.handle_plain()
      }
    0x3A =>
      if self.flavor.autolinks &&
        self.last_bracket < 0 &&
        self.try_url_autolink() {
        ()
      } else {
        self.handle_plain()
      }
    0x77 =>
      if self.flavor.autolinks &&
        self.last_bracket < 0 &&
        self.try_www_autolink() {
        ()
      } else {
        self.handle_plain()
      }
    _ => self.handle_plain()
  }
}

///|
/// A run of text up to the next character that could start something.
fn Subject::handle_plain(self : Subject) -> Unit {
  let start = self.pos
  let mut end = start + 1
  while end < self.input.length() && !self.is_special(self.peek(end)) {
    end = end + 1
  }
  self.pos = end
  let mut text = self.input.clamped_view(start~, end~)
  if @text.is_line_end(self.peek(self.pos)) {
    text = rtrim_view(text)
  }
  if self.flavor.smart {
    // The run is trimmed the same way first, so the transform sees what is kept.
    let stop = start + text.length()
    let _ = self.add_text(@text.smarten_run(self.input, start, stop)[:])
  } else {
    let _ = self.add_text(text)
  }
}

///|
/// A soft or hard line break.
fn Subject::handle_newline(self : Subject) -> Unit {
  let nlpos = self.pos
  if self.peek(self.pos) == 0x0D {
    self.pos = self.pos + 1
  }
  if self.peek(self.pos) == 0x0A {
    self.pos = self.pos + 1
  }
  self.skip_spaces()
  if nlpos > 1 && self.peek(nlpos - 1) == 0x20 && self.peek(nlpos - 2) == 0x20 {
    let _ = self.add_break(HardBreakNode)
  } else {
    let _ = self.add_break(SoftBreakNode)
  }
}

///|
/// A code span, or the backticks themselves when no run closes it.
fn Subject::handle_backticks(self : Subject) -> Unit {
  let start = self.pos
  while self.peek(self.pos) == 0x60 {
    self.pos = self.pos + 1
  }
  let run = self.pos - start
  let content_start = self.pos
  let end = self.scan_to_closing_backticks(run)
  if end == 0 {
    self.pos = content_start
    let _ = self.add_text(self.input.clamped_view(start~, end=content_start))
    return
  }
  let raw = self.input.clamped_view(start=content_start, end=end - run)
  let code = @text.normalize_code(raw)
  let node = self.tree.make(CodeNode, code, code.length(), "")
  self.tree.append_child(self.root, node)
  self.pos = end
}

///|
/// The position after a closing backtick run of the same width, or zero.
fn Subject::scan_to_closing_backticks(self : Subject, run : Int32) -> Int32 {
  if run > 80 {
    return 0
  }
  if self.scanned_for_backticks && self.backticks[run] <= self.pos {
    return 0
  }
  while true {
    while !self.eof() && self.peek(self.pos) != 0x60 {
      self.pos = self.pos + 1
    }
    if self.eof() {
      break
    }
    let mut count = 0
    while self.peek(self.pos) == 0x60 {
      self.pos = self.pos + 1
      count = count + 1
    }
    if count <= 80 {
      self.backticks[count] = self.pos - count
    }
    if count == run {
      return self.pos
    }
  }
  self.scanned_for_backticks = true
  0
}

///|
/// A backslash escape, a hard break, or a lone backslash.
fn Subject::handle_backslash(self : Subject) -> Unit {
  self.pos = self.pos + 1
  if @text.is_ascii_punct(self.peek(self.pos)) {
    let start = self.pos - 1
    self.pos = self.pos + 1
    let _ = self.add_text(
      self.input.clamped_view(start=start + 1, end=self.pos),
    )
  } else if !self.eof() && self.skip_line_end() {
    let _ = self.add_break(HardBreakNode)
  } else {
    let _ = self.add_text("\\")
  }
}

///|
/// A character reference, or a lone ampersand.
fn Subject::handle_entity(self : Subject) -> Unit {
  let (value, len) = @text.entity_at(self.input[:], self.pos)
  if len == 0 {
    self.pos = self.pos + 1
    let _ = self.add_text("&")
  } else {
    self.pos = self.pos + len
    let _ = self.add_text(value[:])
  }
}

///|
/// An autolink or a raw HTML tag, or a lone `<`.
fn Subject::handle_pointy_brace(self : Subject) -> Unit {
  let n = self.input.length()
  self.pos = self.pos + 1
  let text = self.input[:]
  let after = self.pos
  let uri = @text.scan_autolink_uri(text, after)
  if uri > 0 {
    let raw = text.clamped_view(start=after, end=after + uri - 1)
    self.pos = self.pos + uri
    self.make_autolink(raw, false)
    return
  }
  let email = @text.scan_autolink_email(text, after)
  if email > 0 {
    let raw = text.clamped_view(start=after, end=after + email - 1)
    self.pos = self.pos + email
    self.make_autolink(raw, true)
    return
  }
  let mut raw_len = 0
  let c = @text.cu(text, after)
  if c == 0x21 {
    if @text.cu(text, after + 1) == 0x2D && @text.cu(text, after + 2) == 0x2D {
      if @text.cu(text, after + 3) == 0x3E {
        raw_len = 5
      } else if @text.cu(text, after + 3) == 0x2D &&
        @text.cu(text, after + 4) == 0x3E {
        raw_len = 6
      } else {
        let len = @text.scan_html_comment(text, after + 1)
        if len > 0 {
          raw_len = len + 2
        }
      }
    } else if @text.cu(text, after + 1) == 0x5B {
      let len = @text.scan_html_cdata(text, after + 2)
      if len > 0 {
        // The construct is `<![` plus what the scanner covers from `CDATA[`.
        raw_len = len + 3
      }
    } else {
      let len = @text.scan_html_declaration(text, after + 1)
      if len > 0 {
        raw_len = len + 2
      }
    }
  } else if c == 0x3F {
    let len = @text.scan_html_pi(text, after + 1)
    if len > 0 {
      raw_len = len + 2
    }
  } else {
    let len = @text.scan_html_tag(text, after)
    if len > 0 {
      raw_len = len + 1
    }
  }
  if raw_len > 0 && after - 1 + raw_len <= n {
    let raw = text.clamped_view(start=after - 1, end=after - 1 + raw_len)
    let node = self.tree.make(HtmlNode, raw.to_owned(), raw.length(), "")
    self.tree.append_child(self.root, node)
    self.pos = after - 1 + raw_len
    return
  }
  let _ = self.add_text("<")
}

///|
/// A link made from an autolink, whose text is the destination as written.
fn Subject::make_autolink(
  self : Subject,
  raw : StringView,
  is_email : Bool,
) -> Unit {
  let destination = if is_email {
    "mailto:" + @text.html_unescape(@text.trim_view(raw))
  } else {
    @text.html_unescape(@text.trim_view(raw))
  }
  let link = self.tree.make(LinkNode, destination, destination.length(), "")
  self.tree.append_child(self.root, link)
  let text = self.tree.make(TextNode, raw.to_owned(), raw.length(), "")
  self.tree.append_child(link, text)
}

///|
/// A run of `*` or `_`, which may open or close emphasis.
fn Subject::handle_delim(self : Subject, c : Int32) -> Unit {
  let start = self.pos
  let (count, can_open, can_close) = self.scan_delims(c)
  let text = self.input.clamped_view(start~, end=self.pos)
  let node = self.add_text(text)
  if (can_open || can_close) && count > 0 {
    self.push_delimiter(c, can_open, can_close, node)
  }
}
