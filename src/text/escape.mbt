// HTML5 entities, backslash unescaping, URL cleaning, and HTML escaping.

///|
/// Look up a named character reference by its name, without the `&` and `;`.
pub fn entity_by_name(name : StringView) -> String? {
  let mut low = 0
  let mut high = entity_names.length() - 1
  while low <= high {
    let mid = (low + high) / 2
    let order = entity_names[mid][:].lexical_compare(name)
    if order == 0 {
      return Some(entity_values[mid])
    } else if order < 0 {
      low = mid + 1
    } else {
      high = mid - 1
    }
  }
  None
}

///|
/// The upper case hexadecimal digit for a value below sixteen.
fn hex_digit(value : Int32) -> Char {
  Int32::unsafe_to_char(
    if value < 10 {
      0x30 + value
    } else {
      0x41 + value - 10
    },
  )
}

///|
/// Encode a code point as the UTF-8 percent escapes an href may hold.
pub fn write_percent_encoded(buf : StringBuilder, cp : Int32) -> Unit {
  let bytes : Array[Int32] = []
  if cp < 0x80 {
    bytes.push(cp)
  } else if cp < 0x800 {
    bytes.push(0xC0 | (cp >> 6))
    bytes.push(0x80 | (cp & 0x3F))
  } else if cp < 0x10000 {
    bytes.push(0xE0 | (cp >> 12))
    bytes.push(0x80 | ((cp >> 6) & 0x3F))
    bytes.push(0x80 | (cp & 0x3F))
  } else {
    bytes.push(0xF0 | (cp >> 18))
    bytes.push(0x80 | ((cp >> 12) & 0x3F))
    bytes.push(0x80 | ((cp >> 6) & 0x3F))
    bytes.push(0x80 | (cp & 0x3F))
  }
  for byte in bytes {
    buf.write_char('%')
    buf.write_char(hex_digit(byte >> 4))
    buf.write_char(hex_digit(byte & 0xF))
  }
}

///|
/// The replacement text of the entity reference at `pos` and how many code
/// units it spans, or `("", 0)` when there is none there. `pos` points at `&`.
pub fn entity_at(text : StringView, pos : Int32) -> (String, Int32) {
  let n = text.length()
  let mut i = pos + 1
  if cu(text, i) != 0x23 {
    let mut name_len = 0
    while name_len < 32 && is_alnum(cu(text, i + name_len)) {
      name_len = name_len + 1
    }
    if name_len < 2 || cu(text, i + name_len) != 0x3B {
      return ("", 0)
    }
    match entity_by_name(text.clamped_view(start=i, end=i + name_len)) {
      Some(value) => (value, name_len + 2)
      None => ("", 0)
    }
  } else {
    i = i + 1
    let mut value = 0
    let mut digits = 0
    if cu(text, i) == 0x78 || cu(text, i) == 0x58 {
      i = i + 1
      while digits < 6 {
        let c = cu(text, i)
        let digit = if c >= 0x30 && c <= 0x39 {
          c - 0x30
        } else if c >= 0x61 && c <= 0x66 {
          c - 0x57
        } else if c >= 0x41 && c <= 0x46 {
          c - 0x37
        } else {
          break
        }
        value = value * 16 + digit
        digits = digits + 1
        i = i + 1
      }
    } else {
      while digits < 7 && is_digit(cu(text, i)) {
        value = value * 10 + (cu(text, i) - 0x30)
        digits = digits + 1
        i = i + 1
      }
    }
    if digits == 0 || cu(text, i) != 0x3B || i >= n + 1 {
      return ("", 0)
    }
    if value == 0 || value > 0x10FFFF || (value >= 0xD800 && value <= 0xDFFF) {
      value = 0xFFFD
    }
    let buf = StringBuilder()
    buf.write_char(Int32::unsafe_to_char(value))
    (buf.to_string(), i + 1 - pos)
  }
}

///|
/// Replace every entity reference in `text` by what it stands for.
pub fn html_unescape(text : StringView) -> String {
  if !text.contains_char('&') {
    return text.to_owned()
  }
  let buf = StringBuilder()
  let n = text.length()
  let mut i = 0
  while i < n {
    if cu(text, i) == 0x26 {
      let (value, len) = entity_at(text, i)
      if len > 0 {
        buf.write_string(value)
        i = i + len
        continue
      }
    }
    let c = char_at(text, i)
    buf.write_char(c)
    i = i + c.utf16_len()
  }
  buf.to_string()
}

///|
/// Remove the backslashes in front of ASCII punctuation.
pub fn unescape_backslashes(text : StringView) -> String {
  if !text.contains_char('\\') {
    return text.to_owned()
  }
  let buf = StringBuilder()
  let n = text.length()
  let mut i = 0
  while i < n {
    if cu(text, i) == 0x5C && is_ascii_punct(cu(text, i + 1)) {
      i = i + 1
    }
    buf.write_char(char_at(text, i))
    i = i + char_at(text, i).utf16_len()
  }
  buf.to_string()
}

///|
/// A link destination as the tree keeps it: trimmed, entities and backslash
/// escapes resolved.
pub fn clean_url(text : StringView) -> String {
  let trimmed = trim_view(text)
  if trimmed.is_empty() {
    return ""
  }
  unescape_backslashes(html_unescape(trimmed))
}

///|
/// A link title as the tree keeps it: surrounding quotes removed, entities and
/// backslash escapes resolved.
pub fn clean_title(text : StringView) -> String {
  if text.is_empty() {
    return ""
  }
  let first = text.at(0).to_int()
  let last = text.at(text.length() - 1).to_int()
  let inner = if (first == 0x27 && last == 0x27) ||
    (first == 0x28 && last == 0x29) ||
    (first == 0x22 && last == 0x22) {
    text.clamped_view(start=1, end=text.length() - 1)
  } else {
    text
  }
  unescape_backslashes(html_unescape(inner))
}

///|
/// Write `text` with the four characters that matter inside HTML escaped.
pub fn write_html_escaped(buf : StringBuilder, text : StringView) -> Unit {
  for c in text {
    match c {
      '&' => buf.write_string("&amp;")
      '<' => buf.write_string("&lt;")
      '>' => buf.write_string("&gt;")
      '"' => buf.write_string("&quot;")
      _ => buf.write_char(c)
    }
  }
}

///|
/// Whether a code point may appear in an href as it is.
pub fn is_href_safe(c : Int32) -> Bool {
  if (c >= 0x30 && c <= 0x39) ||
    (c >= 0x41 && c <= 0x5A) ||
    (c >= 0x61 && c <= 0x7A) {
    return true
  }
  match c {
    0x21
    | 0x23
    | 0x24
    | 0x25
    | 0x28
    | 0x29
    | 0x2A
    | 0x2B
    | 0x2C
    | 0x2D
    | 0x2E
    | 0x2F
    | 0x3A
    | 0x3B
    | 0x3D
    | 0x3F
    | 0x40
    | 0x5F
    | 0x7E => true
    _ => false
  }
}

///|
/// Write a link destination the way an `href` attribute needs it.
pub fn write_href_escaped(buf : StringBuilder, text : StringView) -> Unit {
  for c in text {
    let cp = c.to_int()
    if c == '&' {
      buf.write_string("&amp;")
    } else if c == '\'' {
      buf.write_string("&#x27;")
    } else if cp < 0x80 && is_href_safe(cp) {
      buf.write_char(c)
    } else {
      write_percent_encoded(buf, cp)
    }
  }
}

///|
/// Whether a destination would run script or reach the local file system.
pub fn is_dangerous_url(url : StringView) -> Bool {
  let lower = url.to_lower().to_owned()
  if lower.has_prefix("javascript:"[:]) ||
    lower.has_prefix("vbscript:"[:]) ||
    lower.has_prefix("file:"[:]) {
    return true
  }
  if lower.has_prefix("data:"[:]) {
    return !(lower.has_prefix("data:image/png"[:]) ||
      lower.has_prefix("data:image/gif"[:]) ||
      lower.has_prefix("data:image/jpeg"[:]) ||
      lower.has_prefix("data:image/webp"[:]))
  }
  false
}
