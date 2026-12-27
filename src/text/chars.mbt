// Character classification helpers operating on UTF-16 code units.

///|
/// The code unit at `i`, or zero when `i` is past the end.
pub fn cu(text : StringView, i : Int32) -> Int32 {
  if i >= 0 && i < text.length() {
    text.at(i).to_int()
  } else {
    0
  }
}

///|
pub fn is_ascii_punct(c : Int32) -> Bool {
  (c >= 0x21 && c <= 0x2F) ||
  (c >= 0x3A && c <= 0x40) ||
  (c >= 0x5B && c <= 0x60) ||
  (c >= 0x7B && c <= 0x7E)
}

///|
/// Any ASCII whitespace, the set the reference implementation accepts after a
/// list marker.
pub fn is_ascii_space(c : Int32) -> Bool {
  c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0B || c == 0x0C || c == 0x0D
}

///|
/// What trimming removes from the end of a line.
pub fn is_blank_char(c : Int32) -> Bool {
  c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0x0B || c == 0x0C
}

///|
pub fn is_space_or_tab(c : Int32) -> Bool {
  c == 0x20 || c == 0x09
}

///|
pub fn is_line_end(c : Int32) -> Bool {
  c == 0x0A || c == 0x0D
}

///|
pub fn is_digit(c : Int32) -> Bool {
  c >= 0x30 && c <= 0x39
}

///|
pub fn is_alpha(c : Int32) -> Bool {
  (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A)
}

///|
pub fn is_alnum(c : Int32) -> Bool {
  is_alpha(c) || is_digit(c)
}

///|
/// Cut `text` into lines, each ending with `\n`.
pub fn split_lines(text : String) -> Array[String] {
  let out : Array[String] = []
  let n = text.length()
  let mut start = 0
  let mut i = 0
  while i < n {
    if cu(text[:], i) == 0x0A {
      out.push(text.clamped_view(start~, end=i + 1).to_owned())
      start = i + 1
    }
    i = i + 1
  }
  if start < n {
    out.push(text.clamped_view(start~, end=n).to_owned() + "\n")
  }
  out
}

///|
/// Undo platform line endings, drop a leading BOM, and replace NUL bytes.
pub fn normalize_input(text : StringView) -> String {
  let buf = StringBuilder()
  let mut started = false
  let mut skip_newline = false
  for c in text {
    if skip_newline {
      skip_newline = false
      if c == '\n' {
        continue
      }
    }
    if !started {
      started = true
      if c == '\u{FEFF}' {
        continue
      }
    }
    if c == '\r' {
      buf.write_char('\n')
      skip_newline = true
    } else if c == '\u{0}' {
      buf.write_char('\u{FFFD}')
    } else {
      buf.write_char(c)
    }
  }
  buf.to_string()
}
