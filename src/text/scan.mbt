// Shared whitespace, link title, autolink, and table cell scanners.

///|
/// `[ \t\v\f\r\n]+`.
pub fn scan_spacechars(text : StringView, start : Int32) -> Int32 {
  let mut i = start
  while true {
    let c = cu(text, i)
    if c == 0x20 ||
      c == 0x09 ||
      c == 0x0B ||
      c == 0x0C ||
      c == 0x0D ||
      c == 0x0A {
      i = i + 1
    } else {
      break
    }
  }
  i - start
}

///|
/// `[#]{1,6} ([ \t]+|[\r\n])`, returning the whole match including the space

///|
/// quote nesting is allowed.
pub fn scan_link_title(text : StringView, start : Int32) -> Int32 {
  let open = cu(text, start)
  let close = match open {
    0x22 => 0x22
    0x27 => 0x27
    0x28 => 0x29
    _ => return 0
  }
  let mut i = start + 1
  while true {
    let c = cu(text, i)
    if c == 0 {
      return 0
    }
    if c == 0x5C && is_ascii_punct(cu(text, i + 1)) {
      i = i + 2
      continue
    }
    if c == close {
      return i + 1 - start
    }
    if c == open && open == 0x28 {
      return 0
    }
    i = i + 1
  }
  abort("unreachable")
}

///|
/// A URI autolink after the `<`, including its `>`.
pub fn scan_autolink_uri(text : StringView, start : Int32) -> Int32 {
  let mut i = start
  if !is_alpha(cu(text, i)) {
    return 0
  }
  i = i + 1
  let mut scheme = 1
  while true {
    let c = cu(text, i)
    if is_alnum(c) || c == 0x2E || c == 0x2B || c == 0x2D {
      i = i + 1
      scheme = scheme + 1
    } else {
      break
    }
  }
  if scheme < 2 || scheme > 32 || cu(text, i) != 0x3A {
    return 0
  }
  i = i + 1
  while true {
    let c = cu(text, i)
    if c == 0 {
      return 0
    }
    if c == 0x3E {
      return i + 1 - start
    }
    if c <= 0x20 || c == 0x3C {
      return 0
    }
    i = i + 1
  }
  abort("unreachable")
}

///|
/// An email autolink after the `<`, including its `>`.
pub fn scan_autolink_email(text : StringView, start : Int32) -> Int32 {
  let mut i = start
  while true {
    let c = cu(text, i)
    if is_alnum(c) ||
      c == 0x2E ||
      c == 0x21 ||
      c == 0x23 ||
      c == 0x24 ||
      c == 0x25 ||
      c == 0x26 ||
      c == 0x27 ||
      c == 0x2A ||
      c == 0x2B ||
      c == 0x2F ||
      c == 0x3D ||
      c == 0x3F ||
      c == 0x5E ||
      c == 0x5F ||
      c == 0x60 ||
      c == 0x7B ||
      c == 0x7C ||
      c == 0x7D ||
      c == 0x7E ||
      c == 0x2D {
      i = i + 1
    } else {
      break
    }
  }
  if cu(text, i) != 0x40 {
    return 0
  }
  i = i + 1
  // One domain label: alphanumeric, up to 63 characters, no trailing hyphen.
  while true {
    if !is_alnum(cu(text, i)) {
      break
    }
    let mut j = i + 1
    while j - i <= 62 && (is_alnum(cu(text, j)) || cu(text, j) == 0x2D) {
      j = j + 1
    }
    if cu(text, j - 1) == 0x2D {
      // Back off the trailing hyphens; the label has to end alphanumeric.
      while j - 1 > i && cu(text, j - 1) == 0x2D {
        j = j - 1
      }
    }
    i = j
    if cu(text, i) == 0x2E {
      i = i + 1
      if is_alnum(cu(text, i)) {
        continue
      }
    }
    break
  }
  if cu(text, i) == 0x3E {
    return i + 1 - start
  }
  0
}

///|
/// A table's delimiter row: optional leading pipe, then one cell per column of
/// the form `:?-+:?`, separated by pipes, with an optional trailing pipe.
pub fn scan_table_start(text : StringView, start : Int32) -> Int32 {
  let n = text.length()
  let mut i = start
  if cu(text, i) == 0x7C {
    i = i + 1
  }
  while true {
    // One marker.
    let column_start = i
    while is_space_or_tab(cu(text, i)) {
      i = i + 1
    }
    if cu(text, i) == 0x3A {
      i = i + 1
    }
    let mut hyphens = 0
    while cu(text, i) == 0x2D {
      hyphens = hyphens + 1
      i = i + 1
    }
    if hyphens == 0 {
      return 0
    }
    if cu(text, i) == 0x3A {
      i = i + 1
    }
    while is_space_or_tab(cu(text, i)) {
      i = i + 1
    }
    if i == column_start {
      return 0
    }
    if cu(text, i) == 0x7C {
      i = i + 1
      // A trailing pipe may end the row, otherwise another column follows.
      let mut j = i
      while is_space_or_tab(cu(text, j)) {
        j = j + 1
      }
      if is_line_end(cu(text, j)) {
        return j - start
      }
      continue
    }
    break
  }
  if is_line_end(cu(text, i)) {
    i - start
  } else if i == n {
    0
  } else {
    0
  }
}

///|
/// One table cell: everything up to the next unescaped pipe or the end of the
/// line, escapes honoured.
pub fn scan_table_cell(text : StringView, start : Int32) -> Int32 {
  let mut i = start
  while true {
    let c = cu(text, i)
    if c == 0 || c == 0x0A || c == 0x0D || c == 0x7C {
      return i - start
    }
    if c == 0x5C && is_ascii_punct(cu(text, i + 1)) {
      i = i + 2
      continue
    }
    i = i + 1
  }
  abort("unreachable")
}

///|
/// A pipe and the spaces after it.
pub fn scan_table_cell_end(text : StringView, start : Int32) -> Int32 {
  if cu(text, start) != 0x7C {
    return 0
  }
  let mut i = start + 1
  while is_space_or_tab(cu(text, i)) ||
        cu(text, i) == 0x0B ||
        cu(text, i) == 0x0C {
    i = i + 1
  }
  i - start
}

///|
/// The spaces and newline that end a table row.
pub fn scan_table_row_end(text : StringView, start : Int32) -> Int32 {
  let mut i = start
  while is_space_or_tab(cu(text, i)) ||
        cu(text, i) == 0x0B ||
        cu(text, i) == 0x0C {
    i = i + 1
  }
  if is_line_end(cu(text, i)) {
    i + 1 - start
  } else {
    0
  }
}
