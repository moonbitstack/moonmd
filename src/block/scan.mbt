// @ast.Block-level scanners (ATX/Setext headings, code fences, thematic breaks, footnotes).

///|
fn scan_atx_heading_start(text : StringView, start : Int32) -> Int32 {
  let mut i = start
  while @text.cu(text, i) == 0x23 && i - start < 7 {
    i = i + 1
  }
  let hashes = i - start
  if hashes < 1 || hashes > 6 {
    return 0
  }
  let c = @text.cu(text, i)
  if @text.is_space_or_tab(c) {
    while @text.is_space_or_tab(@text.cu(text, i)) {
      i = i + 1
    }
    return i - start
  }
  if @text.is_line_end(c) {
    return i - start
  }
  0
}

///|
/// `[=]+ [ \t]* [\r\n]` for level one, `[-]+ [ \t]* [\r\n]` for level two.
fn scan_setext_heading_line(text : StringView, start : Int32) -> Int32 {
  let c = @text.cu(text, start)
  if c != 0x3D && c != 0x2D {
    return 0
  }
  let mut i = start
  while @text.cu(text, i) == c {
    i = i + 1
  }
  while @text.is_space_or_tab(@text.cu(text, i)) {
    i = i + 1
  }
  if @text.is_line_end(@text.cu(text, i)) {
    if c == 0x3D {
      1
    } else {
      2
    }
  } else {
    0
  }
}

///|
/// An opening code fence: three or more backticks not followed by another
/// backtick on the line, or three or more tildes. Returns the number of fence
/// characters.
fn scan_open_code_fence(text : StringView, start : Int32) -> Int32 {
  let c = @text.cu(text, start)
  if c != 0x60 && c != 0x7E {
    return 0
  }
  let mut i = start
  while @text.cu(text, i) == c {
    i = i + 1
  }
  let fence = i - start
  if fence < 3 {
    return 0
  }
  while true {
    let d = @text.cu(text, i)
    if d == 0 {
      return 0
    } else if @text.is_line_end(d) {
      return fence
    } else if c == 0x60 && d == 0x60 {
      return 0
    }
    i = i + 1
  }
  fence
}

///|
/// A closing code fence: three or more of the fence character followed only by
/// spaces. Returns the number of fence characters.
fn scan_close_code_fence(text : StringView, start : Int32) -> Int32 {
  let c = @text.cu(text, start)
  if c != 0x60 && c != 0x7E {
    return 0
  }
  let mut i = start
  while @text.cu(text, i) == c {
    i = i + 1
  }
  let fence = i - start
  if fence < 3 {
    return 0
  }
  while @text.is_space_or_tab(@text.cu(text, i)) {
    i = i + 1
  }
  if @text.is_line_end(@text.cu(text, i)) {
    fence
  } else {
    0
  }
}

///|
/// Three or more `-`, `*` or `_` on a line of their own, spaces allowed between
/// them. Returns the match length, or zero.
fn scan_thematic_break(text : StringView, start : Int32) -> Int32 {
  let c = @text.cu(text, start)
  if c != 0x2A && c != 0x5F && c != 0x2D {
    return 0
  }
  let mut i = start
  let mut count = 0
  while true {
    let d = @text.cu(text, i)
    if d == c {
      count = count + 1
      i = i + 1
    } else if d == 0x20 || d == 0x09 {
      i = i + 1
    } else {
      break
    }
  }
  if count >= 3 && @text.is_line_end(@text.cu(text, i)) {
    i - start
  } else {
    0
  }
}

///|
/// The opening of a footnote definition, `[^label]:`: a caret, a label that
/// holds nothing but a `]`, a space, a tab or a line ending, a colon, and the
/// run of spaces or tabs the reference tolerates after it. Returns the number of
/// code units the opening spans, or zero.
fn scan_footnote_definition(text : StringView, start : Int32) -> Int32 {
  if @text.cu(text, start) != 0x5B {
    return 0
  }
  if @text.cu(text, start + 1) != 0x5E {
    return 0
  }
  let n = text.length()
  let mut i = start + 2
  let mut saw = false
  while i < n {
    let c = @text.cu(text, i)
    if c == 0x5D {
      if saw && @text.cu(text, i + 1) == 0x3A {
        // The spaces and tabs after the colon belong to the marker, so the
        // body begins at the first character that is not one of them.
        i = i + 2
        while @text.cu(text, i) == 0x20 || @text.cu(text, i) == 0x09 {
          i = i + 1
        }
        return i - start
      }
      return 0
    }
    if c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D {
      return 0
    }
    saw = true
    i = i + 1
  }
  0
}
