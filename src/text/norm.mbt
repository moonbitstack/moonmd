// Normalization, trimming, surrogate-aware indexing, and Unicode lookups.

///|
/// Whether the text holds nothing but spaces, tabs and newlines.
pub fn is_blank(text : StringView) -> Bool {
  for c in text {
    if c != ' ' && c != '\t' && c != '\n' && c != '\r' {
      return false
    }
  }
  true
}

///|
/// Drop the spaces, tabs and line endings at both ends.
pub fn trim_view(text : StringView) -> StringView {
  text.trim(chars=" \t\r\n\u{0B}\u{0C}"[:])
}

///|
/// The Unicode character at `i`, taking a surrogate pair as one.
pub fn char_at(text : StringView, i : Int32) -> Char {
  match text.get_char(i) {
    Some(c) => c
    None => '\u{0}'
  }
}

///|
/// The Unicode character just before `i`, taking a surrogate pair as one.
pub fn char_before(text : StringView, i : Int32) -> Char {
  if i <= 0 {
    return '\n'
  }
  let last = char_at(text, i - 1)
  if i >= 2 && last.to_int() >= 0xDC00 && last.to_int() <= 0xDFFF {
    let high = char_at(text, i - 2)
    if high.to_int() >= 0xD800 && high.to_int() <= 0xDBFF {
      return combine_surrogates(char_at(text, i - 2), last)
    }
  }
  last
}

///|
fn combine_surrogates(high : Char, low : Char) -> Char {
  let cp = 0x10000 + ((high.to_int() - 0xD800) << 10) + (low.to_int() - 0xDC00)
  Int32::unsafe_to_char(cp)
}

///|
/// The Unicode White_Space property.
pub fn is_unicode_space(c : Char) -> Bool {
  let cp = c.to_int()
  let mut low = 0
  let mut high = whitespace_code_points.length() - 1
  while low <= high {
    let mid = (low + high) / 2
    let value = whitespace_code_points[mid]
    if value == cp {
      return true
    } else if value < cp {
      low = mid + 1
    } else {
      high = mid - 1
    }
  }
  false
}

///|
/// The P general category alone, which is what a host name stops at: a symbol
/// may be part of one, an emoji included.
pub fn is_unicode_punctuation_only(c : Char) -> Bool {
  let cp = c.to_int()
  let mut low = 0
  let mut high = punctuation_only_ranges.length() / 2 - 1
  while low <= high {
    let mid = (low + high) / 2
    let start = punctuation_only_ranges[mid * 2]
    let end = punctuation_only_ranges[mid * 2 + 1]
    if cp < start {
      high = mid - 1
    } else if cp > end {
      low = mid + 1
    } else {
      return true
    }
  }
  false
}

///|
/// The P or S general category.
pub fn is_unicode_punct(c : Char) -> Bool {
  let cp = c.to_int()
  let mut low = 0
  let mut high = punctuation_ranges.length() / 2 - 1
  while low <= high {
    let mid = (low + high) / 2
    let start = punctuation_ranges[mid * 2]
    let end = punctuation_ranges[mid * 2 + 1]
    if cp < start {
      high = mid - 1
    } else if cp > end {
      low = mid + 1
    } else {
      return true
    }
  }
  false
}

///|
/// Turn the code span's newlines into spaces and drop one space at each end
/// when the span is not made of spaces only.
pub fn normalize_code(text : StringView) -> String {
  let buf = StringBuilder()
  let mut has_content = false
  for c in text {
    if c == '\r' {
      continue
    }
    if c == '\n' {
      buf.write_char(' ')
    } else {
      buf.write_char(c)
      if c != ' ' {
        has_content = true
      }
    }
  }
  let result = buf.to_string()
  if has_content &&
    result.length() >= 2 &&
    result.at(0).to_int() == 0x20 &&
    result.at(result.length() - 1).to_int() == 0x20 {
    return result.clamped_view(start=1, end=result.length() - 1).to_owned()
  }
  result
}

///|
/// How a link label compares: case folded, trimmed, inner whitespace collapsed.
pub fn normalize_label(text : StringView) -> String {
  let folded = StringBuilder()
  for c in text {
    match fold_lookup(c.to_int()) {
      Some(value) => folded.write_string(value)
      None => folded.write_char(c)
    }
  }
  let buf = StringBuilder()
  let mut pending_space = false
  let mut written = 0
  for c in folded.to_string() {
    if c == ' ' ||
      c == '\t' ||
      c == '\n' ||
      c == '\r' ||
      c == '\u{0B}' ||
      c == '\u{0C}' {
      pending_space = true
    } else {
      if pending_space && written > 0 {
        buf.write_char(' ')
        written = written + 1
      }
      pending_space = false
      buf.write_char(c)
      written = written + 1
    }
  }
  buf.to_string()
}

///|
/// The full case folding of a code point, if it differs from the character.
pub fn fold_lookup(cp : Int32) -> String? {
  let mut low = 0
  let mut high = fold_from.length() - 1
  while low <= high {
    let mid = (low + high) / 2
    let value = fold_from[mid]
    if value == cp {
      return Some(fold_to[mid])
    } else if value < cp {
      low = mid + 1
    } else {
      high = mid - 1
    }
  }
  None
}
