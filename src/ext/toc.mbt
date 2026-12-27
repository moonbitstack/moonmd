// Heading slug generator (GitHub-compatible), TOC extraction, plain-text
// inline flattening, and link graph extraction.

///|
/// A single entry in a document's table of contents.
pub(all) struct TocEntry {
  level : Int32
  title : String
  slug : String
  line : Int32
}

///|
/// A link or image reference extracted from a document.
pub(all) struct LinkRef {
  dest : String
  title : String
  text : String
  is_image : Bool
}

///|
/// Flatten an inline array into plain text (stripping formatting marks).
pub fn plain_inlines(inlines : Array[@ast.Inline], out : StringBuilder) -> Unit {
  for item in inlines {
    match item {
      Text(t) | Code(t) | Math(t) => out.write_string(t)
      Html(_) => ()
      Emphasis(xs) | Strong(xs) | Strike(xs) => plain_inlines(xs, out)
      Link(link) | Image(link) => plain_inlines(link.content, out)
      Custom(c) => plain_inlines(c.content, out)
      Break(_) => out.write_char(' ')
      FootnoteRef(_) => ()
    }
  }
}

///|
/// Extract plain text from a heading.
pub fn heading_plain_text(h : @ast.Heading) -> String {
  let sb = StringBuilder()
  plain_inlines(h.content, sb)
  sb.to_string()
}

///|
/// Generate a GitHub-compatible heading anchor slug: lowercase, spaces become
/// hyphens, ASCII/Unicode punctuation dropped, CJK/letters/digits preserved.
pub fn slugify(title : StringView) -> String {
  let out = StringBuilder()
  let lower = title.to_lower().to_owned()
  let mut started = false
  for c in lower {
    if c == ' ' || c == '-' {
      if started {
        out.write_char('-')
      }
    } else if c == '_' {
      out.write_char('_')
      started = true
    } else if @text.is_unicode_punct(c) {
      ()
    } else if @text.is_unicode_space(c) {
      if started {
        out.write_char('-')
      }
    } else {
      out.write_char(c)
      started = true
    }
  }
  let s = out.to_string()
  let mut end = s.length()
  while end > 0 && @text.cu(s[:], end - 1) == 0x2D {
    end = end - 1
  }
  s.clamped_view(start=0, end~).to_owned()
}

///|
/// Deduplicate a heading slug against `seen`, appending `-1`, `-2`, ... as
/// GitHub does.
pub fn unique_slug(title : StringView, seen : Map[String, Int32]) -> String {
  let base = slugify(title)
  if !seen.contains(base) {
    seen[base] = 0
    return base
  }
  let mut count = seen[base] + 1
  let mut candidate = "\{base}-\{count}"
  while seen.contains(candidate) {
    count = count + 1
    candidate = "\{base}-\{count}"
  }
  seen[base] = count
  seen[candidate] = 0
  candidate
}

///|
/// Extract a deduplicated table of contents from `blocks`.
pub fn toc_of(
  blocks : Array[@ast.Block],
  lines : Array[@ast.LineSpan],
) -> Array[TocEntry] {
  let out : Array[TocEntry] = []
  let seen : Map[String, Int32] = Map([])
  let has_lines = lines.length() == blocks.length()
  for i = 0; i < blocks.length(); i = i + 1 {
    let line = if has_lines { lines[i].first } else { 0 }
    collect_toc_block(blocks[i], line, seen, out)
  }
  out
}

///|
fn collect_toc_block(
  blk : @ast.Block,
  line : Int32,
  seen : Map[String, Int32],
  out : Array[TocEntry],
) -> Unit {
  match blk {
    Heading(h) => {
      let title = heading_plain_text(h)
      let slug = unique_slug(title[:], seen)
      out.push({ level: h.level, title, slug, line, })
    }
    Quote(children) =>
      for c in children {
        collect_toc_block(c, line, seen, out)
      }
    Alert(a) =>
      for c in a.blocks {
        collect_toc_block(c, line, seen, out)
      }
    Directive(d) =>
      for c in d.blocks {
        collect_toc_block(c, line, seen, out)
      }
    List(list) =>
      for item in list.items {
        for c in item.blocks {
          collect_toc_block(c, line, seen, out)
        }
      }
    Footnote(f) =>
      for c in f.blocks {
        collect_toc_block(c, line, seen, out)
      }
    _ => ()
  }
}

///|
/// Extract all links and images in document order.
pub fn links_of(blocks : Array[@ast.Block]) -> Array[LinkRef] {
  let out : Array[LinkRef] = []
  @ast.walk_blocks(blocks, fn(node) {
    match node {
      Inline(Link(link)) => {
        let sb = StringBuilder()
        plain_inlines(link.content, sb)
        out.push({
          dest: link.dest,
          title: link.title,
          text: sb.to_string(),
          is_image: false,
        })
      }
      Inline(Image(link)) => {
        let sb = StringBuilder()
        plain_inlines(link.content, sb)
        out.push({
          dest: link.dest,
          title: link.title,
          text: sb.to_string(),
          is_image: true,
        })
      }
      _ => ()
    }
  })
  out
}
