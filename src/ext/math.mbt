// Scientific math (`$...$`, `$$...$$`, ```` ```math ````) and generic
// directive (`:::name{attrs} ... :::`) helpers.

///|
/// Whether a fenced code block is a Mermaid diagram block.
pub fn is_mermaid(code : @ast.Code) -> Bool {
  code.fenced && code.info.to_lower() == "mermaid"
}

///|
/// Whether a fenced code block is a math block (` ```math ` or ` ```latex `).
pub fn is_math_fence(info : StringView) -> Bool {
  let lower = @text.trim_view(info).to_lower().to_owned()
  lower == "math"
}

///|
/// Try to match an inline math span (`$...$` or `$$...$$`) at `pos`.
/// Guards against currency values (`$5 and $10`) by requiring that the opening
/// `$` is not followed by ASCII whitespace, and the closing `$` is not preceded
/// by ASCII whitespace or immediately followed by an ASCII digit.
pub fn try_math_inline(input : StringView, pos : Int32) -> (String, Int32)? {
  let n = input.length()
  if pos >= n || @text.cu(input, pos) != 0x24 {
    return None
  }
  // Ignore escaped `$` (handled by caller) and check single vs double `$`.
  let is_double = pos + 1 < n && @text.cu(input, pos + 1) == 0x24
  let open_len = if is_double { 2 } else { 1 }
  let body_start = pos + open_len
  if body_start >= n {
    return None
  }
  let first = @text.cu(input, body_start)
  if !is_double && @text.is_space_or_tab(first) {
    return None
  }
  let mut i = body_start
  while i < n {
    let c = @text.cu(input, i)
    if c == 0x5C && i + 1 < n {
      i = i + 2
      continue
    }
    if c == 0x24 {
      if is_double {
        if i + 1 < n && @text.cu(input, i + 1) == 0x24 {
          let body = input.clamped_view(start=body_start, end=i).to_owned()
          if !body.is_empty() {
            return Some((body, i + 2 - pos))
          }
        }
      } else {
        let prev = @text.cu(input, i - 1)
        let next = @text.cu(input, i + 1)
        if !@text.is_space_or_tab(prev) &&
          !@text.is_digit(next) &&
          i > body_start {
          let body = input.clamped_view(start=body_start, end=i).to_owned()
          return Some((body, i + 1 - pos))
        }
      }
    }
    i = i + 1
  }
  None
}

///|
/// Parse a container directive opening line (`:::name{attrs}` or `:::name`).
/// Returns `(fence_len, name, attrs)` when valid.
pub fn parse_directive_open(line : StringView) -> (Int32, String, String)? {
  let n = line.length()
  let mut colons = 0
  while colons < n && @text.cu(line, colons) == 0x3A {
    colons = colons + 1
  }
  if colons < 3 {
    return None
  }
  let mut i = colons
  while i < n && @text.is_space_or_tab(@text.cu(line, i)) {
    i = i + 1
  }
  let name_start = i
  while i < n &&
        (
          @text.is_alnum(@text.cu(line, i)) ||
          @text.cu(line, i) == 0x2D ||
          @text.cu(line, i) == 0x5F
        ) {
    i = i + 1
  }
  if i == name_start {
    return None
  }
  let name = line.clamped_view(start=name_start, end=i).to_owned()
  let mut attrs = ""
  if i < n && @text.cu(line, i) == 0x7B {
    let attrs_start = i + 1
    let mut j = attrs_start
    while j < n &&
          @text.cu(line, j) != 0x7D &&
          !@text.is_line_end(@text.cu(line, j)) {
      j = j + 1
    }
    if j < n && @text.cu(line, j) == 0x7D {
      attrs = @text.trim_view(line.clamped_view(start=attrs_start, end=j)).to_owned()
      i = j + 1
    } else {
      return None
    }
  }
  while i < n && @text.is_space_or_tab(@text.cu(line, i)) {
    i = i + 1
  }
  if i < n && !@text.is_line_end(@text.cu(line, i)) {
    return None
  }
  Some((colons, name, attrs))
}

///|
/// Whether `line` closes a directive opened with `open_len` colons.
pub fn is_directive_close(line : StringView, open_len : Int32) -> Bool {
  let n = line.length()
  let mut colons = 0
  while colons < n && @text.cu(line, colons) == 0x3A {
    colons = colons + 1
  }
  if colons < open_len {
    return false
  }
  let mut i = colons
  while i < n && @text.is_space_or_tab(@text.cu(line, i)) {
    i = i + 1
  }
  i == n || @text.is_line_end(@text.cu(line, i))
}

///|
/// Check whether `line` opens a block math fence (`$$`).
pub fn is_math_fence_line(line : StringView) -> Bool {
  let trimmed = @text.trim_view(line)
  trimmed == "$$"
}
