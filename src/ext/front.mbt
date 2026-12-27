// Frontmatter extraction (YAML `---`, TOML `+++`, JSON `{...}`) and
// heading-delimited section splitting.

///|
/// Format of leading frontmatter metadata.
pub(all) enum FrontKind {
  Yaml
  Toml
  Json
}

///|
/// Extracted frontmatter metadata block.
pub(all) struct Frontmatter {
  kind : FrontKind
  raw : String
  span : @ast.LineSpan
}

///|
/// A heading-delimited section extracted from a parsed `Document`.
pub(all) struct Section {
  level : Int32
  title : String
  blocks : Array[@ast.Block]
  first_line : Int32
  last_line : Int32
}

///|
fn line_end_after(src : StringView, start : Int32) -> (Int32, Int32) {
  let n = src.length()
  let mut i = start
  while i < n && src[i] != '\n' && src[i] != '\r' {
    i = i + 1
  }
  let end = i
  if i < n && src[i] == '\r' {
    i = i + 1
  }
  if i < n && src[i] == '\n' {
    i = i + 1
  }
  (end, i)
}

///|
/// Extract leading YAML (`---`), TOML (`+++`), or JSON (`{` ... `}`)
/// frontmatter from `src`, returning `(Some(fm), body)` or `(None, src)`.
pub fn extract_frontmatter(src : StringView) -> (Frontmatter?, StringView) {
  let n = src.length()
  if n == 0 {
    return (None, src)
  }
  let (first_end, body_start) = line_end_after(src, 0)
  let first_line = src[0:first_end].to_owned()
  if first_line == "---" || first_line == "+++" {
    let kind : FrontKind = if first_line == "---" { Yaml } else { Toml }
    let mut pos = body_start
    let mut line_no = 2
    while pos < n {
      let (line_end, next_pos) = line_end_after(src, pos)
      let line = src[pos:line_end].to_owned()
      if line == first_line {
        let raw = src[body_start:pos].to_owned()
        let fm : Frontmatter = {
          kind,
          raw,
          span: { first: 1, last: line_no, },
        }
        return (Some(fm), src[next_pos:n])
      }
      pos = next_pos
      line_no = line_no + 1
    }
    return (None, src)
  }
  if first_line.has_prefix("{") {
    let mut depth = 0
    let mut in_str = false
    let mut escape = false
    let mut i = 0
    let mut line_no = 1
    while i < n {
      let c = src[i]
      if c == '\n' {
        line_no = line_no + 1
      }
      if in_str {
        if escape {
          escape = false
        } else if c == '\\' {
          escape = true
        } else if c == '"' {
          in_str = false
        }
      } else if c == '"' {
        in_str = true
      } else if c == '{' {
        depth = depth + 1
      } else if c == '}' {
        depth = depth - 1
        if depth == 0 {
          let (_, next_pos) = line_end_after(src, i + 1)
          // Require trailing whitespace only on the closing brace line.
          let tail = src[i + 1:next_pos]
          if @text.is_blank(tail) {
            let raw = src[0:i + 1].to_owned()
            let fm : Frontmatter = {
              kind: Json,
              raw,
              span: { first: 1, last: line_no, },
            }
            return (Some(fm), src[next_pos:n])
          }
          return (None, src)
        }
      }
      i = i + 1
    }
  }
  (None, src)
}

///|
/// Split leading YAML (`---`) or TOML (`+++`) frontmatter from a Markdown
/// document, returning `(Some(raw), body)` or `(None, src)`.
pub fn split_frontmatter(src : StringView) -> (String?, StringView) {
  let (fm, rest) = extract_frontmatter(src)
  match fm {
    Some(meta) =>
      match meta.kind {
        Yaml | Toml => (Some(meta.raw), rest)
        Json => (None, src)
      }
    None => (None, src)
  }
}

///|
/// Split `blocks` into heading-delimited sections aligned with `lines`.
pub fn sections_of(
  blocks : Array[@ast.Block],
  lines : Array[@ast.LineSpan],
) -> Array[Section] {
  let out : Array[Section] = []
  let has_lines = lines.length() == blocks.length()
  let mut cur_level = 0
  let mut cur_title = ""
  let mut cur_blocks : Array[@ast.Block] = []
  let mut cur_first = 0
  let mut cur_last = 0
  let mut started = false
  for i = 0; i < blocks.length(); i = i + 1 {
    let blk = blocks[i]
    let span_first = if has_lines { lines[i].first } else { 0 }
    let span_last = if has_lines { lines[i].last } else { 0 }
    match blk {
      Heading(h) => {
        if started {
          out.push({
            level: cur_level,
            title: cur_title,
            blocks: cur_blocks,
            first_line: cur_first,
            last_line: cur_last,
          })
        }
        cur_level = h.level
        cur_title = heading_plain_text(h)
        cur_blocks = [blk]
        cur_first = span_first
        cur_last = span_last
        started = true
      }
      _ => {
        if !started {
          cur_level = 0
          cur_title = ""
          cur_blocks = []
          cur_first = span_first
          started = true
        }
        cur_blocks.push(blk)
        cur_last = span_last
      }
    }
  }
  if started {
    out.push({
      level: cur_level,
      title: cur_title,
      blocks: cur_blocks,
      first_line: cur_first,
      last_line: cur_last,
    })
  }
  out
}
