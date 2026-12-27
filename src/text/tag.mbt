// Inline HTML tag, comment, PI, declaration, and CDATA scanners.

///|
/// `[A-Za-z][A-Za-z0-9-]*`, returning its length.
pub fn scan_tag_name(text : StringView, start : Int32) -> Int32 {
  if !is_alpha(cu(text, start)) {
    return 0
  }
  let mut i = start + 1
  while true {
    let c = cu(text, i)
    if is_alnum(c) || c == 0x2D {
      i = i + 1
    } else {
      break
    }
  }
  i - start
}

///|
/// `[a-zA-Z_:][a-zA-Z0-9:._-]*`, returning its length.
pub fn scan_attribute_name(text : StringView, start : Int32) -> Int32 {
  let c = cu(text, start)
  if !(is_alpha(c) || c == 0x5F || c == 0x3A) {
    return 0
  }
  let mut i = start + 1
  while true {
    let d = cu(text, i)
    if is_alnum(d) || d == 0x3A || d == 0x2E || d == 0x5F || d == 0x2D {
      i = i + 1
    } else {
      break
    }
  }
  i - start
}

///|
/// One attribute value, quoted or not, returning its length.
pub fn scan_attribute_value(text : StringView, start : Int32) -> Int32 {
  let c = cu(text, start)
  if c == 0x27 || c == 0x22 {
    let mut i = start + 1
    while true {
      let d = cu(text, i)
      if d == 0 {
        return 0
      }
      if d == c {
        return i + 1 - start
      }
      i = i + 1
    }
  }
  let mut i = start
  while true {
    let d = cu(text, i)
    if d == 0 ||
      d == 0x20 ||
      d == 0x09 ||
      d == 0x0A ||
      d == 0x0B ||
      d == 0x0C ||
      d == 0x0D ||
      d == 0x22 ||
      d == 0x27 ||
      d == 0x3D ||
      d == 0x3C ||
      d == 0x3E ||
      d == 0x60 {
      break
    }
    i = i + 1
  }
  i - start
}

///|
/// An open or close tag, starting at the character after `<`, returning the
/// length of the tag up to and including its `>`.
pub fn scan_html_tag(text : StringView, start : Int32) -> Int32 {
  let mut i = start
  if cu(text, i) == 0x2F {
    // A close tag.
    i = i + 1
    let name = scan_tag_name(text, i)
    if name == 0 {
      return 0
    }
    i = i + name
    while is_space_or_tab(cu(text, i)) ||
          cu(text, i) == 0x0A ||
          cu(text, i) == 0x0C ||
          cu(text, i) == 0x0D {
      i = i + 1
    }
    if cu(text, i) == 0x3E {
      return i + 1 - start
    }
    return 0
  }
  let name = scan_tag_name(text, i)
  if name == 0 {
    return 0
  }
  i = i + name
  while true {
    let before = i
    while is_space_or_tab(cu(text, i)) ||
          cu(text, i) == 0x0A ||
          cu(text, i) == 0x0C ||
          cu(text, i) == 0x0D {
      i = i + 1
    }
    let c = cu(text, i)
    if c == 0x3E {
      return i + 1 - start
    }
    if c == 0x2F && cu(text, i + 1) == 0x3E {
      return i + 2 - start
    }
    if i == before {
      // An attribute has to be separated from the tag name or the one before.
      return 0
    }
    let attribute = scan_attribute_name(text, i)
    if attribute == 0 {
      return 0
    }
    i = i + attribute
    let after_name = i
    while is_space_or_tab(cu(text, i)) ||
          cu(text, i) == 0x0A ||
          cu(text, i) == 0x0C ||
          cu(text, i) == 0x0D {
      i = i + 1
    }
    if cu(text, i) == 0x3D {
      i = i + 1
      while is_space_or_tab(cu(text, i)) ||
            cu(text, i) == 0x0A ||
            cu(text, i) == 0x0C ||
            cu(text, i) == 0x0D {
        i = i + 1
      }
      let value = scan_attribute_value(text, i)
      if value == 0 {
        return 0
      }
      i = i + value
    } else {
      i = after_name
    }
  }
  abort("unreachable")
}

///|
/// An HTML comment, starting at the character after `<`, including its `-->`.
pub fn scan_html_comment(text : StringView, start : Int32) -> Int32 {
  // The caller has already seen `<!`; the body begins with `--`.
  let mut i = start
  if cu(text, i) != 0x2D || cu(text, i + 1) != 0x2D {
    return 0
  }
  i = i + 2
  while true {
    let c = cu(text, i)
    if c == 0 {
      return 0
    }
    if c == 0x2D {
      if cu(text, i + 1) == 0x2D && cu(text, i + 2) == 0x3E {
        return i + 3 - start
      }
    }
    i = i + 1
  }
  abort("unreachable")
}

///|
/// A processing instruction, starting at the character after `<`, including
/// its `?>`.
pub fn scan_html_pi(text : StringView, start : Int32) -> Int32 {
  let mut i = start
  while true {
    let c = cu(text, i)
    if c == 0 {
      if i + 2 <= text.length() && cu(text, i) == 0 && i >= text.length() {
        return 0
      }
      return 0
    }
    if c == 0x3F && cu(text, i + 1) == 0x3E {
      return i + 2 - start
    }
    i = i + 1
  }
  abort("unreachable")
}

///|
/// A markup declaration, starting at the character after `<!`, including the
/// `>`.
pub fn scan_html_declaration(text : StringView, start : Int32) -> Int32 {
  let mut i = start
  if !(cu(text, i) >= 0x41 && cu(text, i) <= 0x5A) {
    return 0
  }
  while cu(text, i) >= 0x41 && cu(text, i) <= 0x5A {
    i = i + 1
  }
  let spaces = scan_spacechars(text, i)
  if spaces == 0 {
    return 0
  }
  i = i + spaces
  while true {
    let c = cu(text, i)
    if c == 0 {
      return 0
    }
    if c == 0x3E {
      return i + 1 - start
    }
    i = i + 1
  }
  abort("unreachable")
}

///|
/// A CDATA section, starting at the character after `<!`, including its `]]>`.
pub fn scan_html_cdata(text : StringView, start : Int32) -> Int32 {
  let mut i = start
  if !starts_with_word(text, i, "CDATA[", text.length()) {
    return 0
  }
  i = i + 6
  while true {
    let c = cu(text, i)
    if c == 0 {
      return 0
    }
    if c == 0x5D && cu(text, i + 1) == 0x5D && cu(text, i + 2) == 0x3E {
      return i + 3 - start
    }
    i = i + 1
  }
  abort("unreachable")
}

///|
/// A link title in quotes or parentheses, including them. One level of escaped
