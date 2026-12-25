// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A heading-delimited section extracted from a parsed `Document`.
///
/// Leading blocks before the first heading appear in a preamble section with
/// `level = 0` and `title = ""`. Each subsequent heading starts a new section
/// capturing all following blocks until the next heading.
pub(all) struct Section {
  level : Int32
  title : String
  blocks : Array[Block]
  first_line : Int32
  last_line : Int32
}

///|
fn plain_inlines(inlines : Array[Inline], out : StringBuilder) -> Unit {
  for item in inlines {
    match item {
      Text(t) | Code(t) | Html(t) => out.write_string(t)
      Emphasis(xs) | Strong(xs) | Strike(xs) => plain_inlines(xs, out)
      Link(link) | Image(link) => plain_inlines(link.content, out)
      Break(_) => out.write_char(' ')
      FootnoteRef(_) => ()
    }
  }
}

///|
fn heading_plain_text(h : Heading) -> String {
  let sb = StringBuilder()
  plain_inlines(h.content, sb)
  sb.to_string()
}

///|
/// Split `self` into heading-delimited sections for chunkers (`moonrag`) and
/// skill/document indexers (`moonskill`).
pub fn Document::sections(self : Document) -> Array[Section] {
  let out : Array[Section] = []
  let has_lines = self.lines.length() == self.blocks.length()
  let mut cur_level = 0
  let mut cur_title = ""
  let mut cur_blocks : Array[Block] = []
  let mut cur_first = 0
  let mut cur_last = 0
  let mut started = false
  for i = 0; i < self.blocks.length(); i = i + 1 {
    let blk = self.blocks[i]
    let span_first = if has_lines { self.lines[i].first } else { 0 }
    let span_last = if has_lines { self.lines[i].last } else { 0 }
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
/// Split leading YAML (`---`) or TOML (`+++`) frontmatter from a Markdown
/// document, returning `(Some(frontmatter), body)` when a properly delimited
/// opening and closing fence appear at the start of `src`, or `(None, src)`
/// otherwise.
pub fn split_frontmatter(src : StringView) -> (String?, StringView) {
  let n = src.length()
  if n < 3 {
    return (None, src)
  }
  let (first_end, body_start) = line_end_after(src, 0)
  let fence = src[0:first_end].to_owned()
  if fence != "---" && fence != "+++" {
    return (None, src)
  }
  let mut pos = body_start
  while pos < n {
    let (line_end, next_pos) = line_end_after(src, pos)
    let line = src[pos:line_end].to_owned()
    if line == fence {
      let fm = src[body_start:pos].to_owned()
      return (Some(fm), src[next_pos:n])
    }
    pos = next_pos
  }
  (None, src)
}
