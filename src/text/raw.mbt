// HTML block start/end scanners (CommonMark §4.6).

///|
/// The names the CommonMark specification lists as block level HTML tags.
let html_block_tags : Array[String] = [
  "address", "article", "aside", "base", "basefont", "blockquote", "body", "caption",
  "center", "col", "colgroup", "dd", "details", "dialog", "dir", "div", "dl", "dt",
  "fieldset", "figcaption", "figure", "footer", "form", "frame", "frameset", "h1",
  "h2", "h3", "h4", "h5", "h6", "head", "header", "hr", "html", "iframe", "legend",
  "li", "link", "main", "menu", "menuitem", "nav", "noframes", "ol", "optgroup",
  "option", "p", "param", "section", "source", "summary", "table", "tbody", "td",
  "tfoot", "th", "thead", "title", "tr", "track", "ul",
]

///|
/// Whether `text` at `i` begins with `word`, ignoring ASCII case.
pub fn starts_with_word(
  text : StringView,
  i : Int32,
  word : StringView,
  limit : Int32,
) -> Bool {
  if i + word.length() > limit {
    return false
  }
  for k = 0; k < word.length(); k = k + 1 {
    let c = cu(text, i + k)
    let d = word.at(k).to_int()
    let left = if c >= 0x41 && c <= 0x5A { c + 0x20 } else { c }
    let right = if d >= 0x41 && d <= 0x5A { d + 0x20 } else { d }
    if left != right {
      return false
    }
  }
  true
}

///|
/// Which kind of HTML block a line opens, as numbered by the specification, or
/// zero. Type seven is `scan_html_block_start_7`, because it depends on the
/// paragraph it would interrupt.
pub fn scan_html_block_start(text : StringView, start : Int32) -> Int32 {
  if cu(text, start) != 0x3C {
    return 0
  }
  let i = start + 1
  let c = cu(text, i)
  if c == 0x21 {
    // `<!--`, `<![CDATA[`, or a declaration.
    if cu(text, i + 1) == 0x2D && cu(text, i + 2) == 0x2D {
      return 2
    }
    if cu(text, i + 1) == 0x5B &&
      starts_with_word(text, i + 2, "CDATA[", text.length()) {
      return 5
    }
    if cu(text, i + 1) >= 0x41 && cu(text, i + 1) <= 0x5A {
      return 4
    }
    return 0
  }
  if c == 0x3F {
    return 3
  }
  let mut j = i
  if cu(text, j) == 0x2F {
    j = j + 1
  }
  for tag in ["script", "pre", "textarea", "style"] {
    if starts_with_word(text, j, tag, text.length()) {
      let d = cu(text, j + tag.length())
      if d == 0x20 ||
        d == 0x09 ||
        d == 0x0B ||
        d == 0x0C ||
        d == 0x0D ||
        d == 0x0A ||
        d == 0x3E {
        // Only an opening tag of these four names starts type one.
        return if j == i { 1 } else { 0 }
      }
    }
  }
  for tag in html_block_tags {
    if starts_with_word(text, j, tag, text.length()) {
      let d = cu(text, j + tag.length())
      if d == 0x20 ||
        d == 0x09 ||
        d == 0x0B ||
        d == 0x0C ||
        d == 0x0D ||
        d == 0x0A {
        return 6
      }
      if d == 0x3E {
        return 6
      }
      if d == 0x2F && cu(text, j + tag.length() + 1) == 0x3E {
        return 6
      }
    }
  }
  0
}

///|
/// Type seven: a complete open or close tag alone on the line.
pub fn scan_html_block_start_7(text : StringView, start : Int32) -> Bool {
  if cu(text, start) != 0x3C {
    return false
  }
  let matched = scan_html_tag(text, start + 1)
  if matched == 0 {
    return false
  }
  let mut i = start + 1 + matched
  while true {
    let c = cu(text, i)
    if c == 0x09 || c == 0x0C || c == 0x20 {
      i = i + 1
    } else {
      break
    }
  }
  is_line_end(cu(text, i))
}

///|
/// Whether the line at `start` closes an HTML block of `kind`.
pub fn scan_html_block_end(
  text : StringView,
  start : Int32,
  kind : Int32,
) -> Bool {
  let n = text.length()
  match kind {
    1 => {
      // A closing `</script>`, `</pre>`, `</textarea>` or `</style>` anywhere.
      let mut found = false
      for tag in ["</script>", "</pre>", "</textarea>", "</style>"] {
        if contains_word(text, start, tag[:], n) {
          found = true
        }
      }
      found
    }
    2 => contains_word(text, start, "-->"[:], n)
    3 => contains_word(text, start, "?>"[:], n)
    4 => contains_word(text, start, ">"[:], n)
    5 => contains_word(text, start, "]]>"[:], n)
    _ => false
  }
}

///|
/// Whether `needle` appears in `text` at or after `start`, compared ignoring
/// ASCII case.
pub fn contains_word(
  text : StringView,
  start : Int32,
  needle : StringView,
  limit : Int32,
) -> Bool {
  let mut i = start
  while i < limit {
    if starts_with_word(text, i, needle, limit) {
      return true
    }
    i = i + 1
  }
  false
}

///|
