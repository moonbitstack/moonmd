// Incremental streaming Markdown parser: feed chunks as they arrive, emit
// settled blocks via `feed`, and snapshot the live unclosed tail via `preview`.

///|
/// A parser that reads a document in pieces.
pub struct Stream {
  mut pending : String
  flavor : @ast.Flavor
  refs : Map[String, @inline.Reference]
  defer_links : Bool
  mut finished : Bool
  mut pending_cr : Bool
}

///|
/// Start a stream.
pub fn Stream::new(
  flavor~ : @ast.Flavor = @ast.gfm,
  defer_links~ : Bool = true,
) -> Stream {
  {
    pending: "",
    flavor,
    refs: (Map([]) : Map[String, @inline.Reference]),
    defer_links,
    finished: false,
    pending_cr: false,
  }
}

///|
/// Take the next piece of the document and return the blocks it completed.
pub fn Stream::feed(self : Stream, chunk : StringView) -> Array[@ast.Block] {
  if self.finished {
    return []
  }
  let normalized = StringBuilder()
  for c in chunk {
    if self.pending_cr {
      self.pending_cr = false
      if c == '\n' {
        continue
      }
    }
    if c == '\r' {
      normalized.write_char('\n')
      self.pending_cr = true
    } else if c == '\u{0}' {
      normalized.write_char('\u{FFFD}')
    } else {
      normalized.write_char(c)
    }
  }
  let text = self.pending + normalized.to_string()
  let mut complete = 0
  let n = text.length()
  let mut i = 0
  while i < n {
    if @text.cu(text[:], i) == 0x0A {
      complete = i + 1
    }
    i = i + 1
  }
  if complete == 0 {
    self.pending = text
    return []
  }
  let ready = text.clamped_view(start=0, end=complete).to_owned()
  let (blocks, cut) = parse_prefix(
    ready,
    self.flavor,
    self.refs,
    self.defer_links,
  )
  self.pending = text.clamped_view(start=cut, end=n).to_owned()
  blocks
}

///|
/// Snapshot the unfinished trailing block without mutating stream state,
/// automatically closing dangling fenced code blocks, bold/italic/strike
/// markers, and inline code spans for flicker-free LLM streaming UIs.
pub fn Stream::preview(self : Stream) -> @ast.Block? {
  if self.finished || @text.is_blank(self.pending[:]) {
    return None
  }
  let healed = auto_close_tail(self.pending)
  let lines = @text.split_lines(healed)
  let preview_refs : Map[String, @inline.Reference] = Map([])
  for k, v in self.refs {
    preview_refs[k] = v
  }
  let (blocks, _) = @block.parse_lines(lines, self.flavor, preview_refs)
  if blocks.is_empty() {
    None
  } else {
    Some(blocks[blocks.length() - 1])
  }
}

///|
/// Close the stream and return whatever was still open.
pub fn Stream::finish(self : Stream) -> Array[@ast.Block] {
  if self.finished {
    return []
  }
  self.finished = true
  let mut text = self.pending
  if text.length() == 0 {
    return []
  }
  if @text.cu(text[:], text.length() - 1) != 0x0A {
    text = text + "\n"
  }
  let parser = @block.BlockParser::new(self.flavor, self.refs)
  for line in @text.split_lines(text) {
    parser.process_line(line)
  }
  parser.close_all()
  @ext.promote_alerts(
    @block.build_blocks(parser.tree, parser.refs, self.flavor, parser.root, -1),
    self.flavor,
  )
}

///|
/// Auto-close dangling fences and simple inline spans for live preview.
fn auto_close_tail(raw : String) -> String {
  let out = StringBuilder()
  out.write_string(raw)
  let mut open_fence_ch = 0
  let mut open_fence_len = 0
  for line in @text.split_lines(raw) {
    let mut lead = 0
    while lead < line.length() && @text.cu(line[:], lead) == 0x20 && lead < 4 {
      lead = lead + 1
    }
    if open_fence_ch == 0 {
      let c = @text.cu(line[:], lead)
      if c == 0x60 || c == 0x7E {
        let mut run = 0
        while @text.cu(line[:], lead + run) == c {
          run = run + 1
        }
        if run >= 3 {
          open_fence_ch = c
          open_fence_len = run
        }
      }
    } else if @text.cu(line[:], lead) == open_fence_ch {
      let mut run = 0
      while @text.cu(line[:], lead + run) == open_fence_ch {
        run = run + 1
      }
      if run >= open_fence_len {
        open_fence_ch = 0
        open_fence_len = 0
      }
    }
  }
  if open_fence_ch != 0 {
    if !raw.has_suffix("\n") {
      out.write_char('\n')
    }
    let ch = Int32::unsafe_to_char(open_fence_ch)
    for _ in 0..<open_fence_len {
      out.write_char(ch)
    }
    out.write_char('\n')
    return out.to_string()
  }
  // Balance simple unclosed inline code / bold / italic markers.
  let mut ticks = 0
  let mut dbl_star = 0
  let mut single_star = 0
  let mut dbl_tilde = 0
  let mut i = 0
  let n = raw.length()
  while i < n {
    let c = @text.cu(raw[:], i)
    if c == 0x5C {
      i = i + 2
      continue
    }
    if c == 0x60 {
      ticks = ticks + 1
      i = i + 1
    } else if c == 0x2A {
      if i + 1 < n && @text.cu(raw[:], i + 1) == 0x2A {
        dbl_star = dbl_star + 1
        i = i + 2
      } else {
        single_star = single_star + 1
        i = i + 1
      }
    } else if c == 0x7E && i + 1 < n && @text.cu(raw[:], i + 1) == 0x7E {
      dbl_tilde = dbl_tilde + 1
      i = i + 2
    } else {
      i = i + 1
    }
  }
  if ticks % 2 == 1 {
    out.write_char('`')
  }
  if dbl_star % 2 == 1 {
    out.write_string("**")
  }
  if single_star % 2 == 1 {
    out.write_char('*')
  }
  if dbl_tilde % 2 == 1 {
    out.write_string("~~")
  }
  if !raw.has_suffix("\n") {
    out.write_char('\n')
  }
  out.to_string()
}

///|
fn parse_prefix(
  text : String,
  flavor : @ast.Flavor,
  refs : Map[String, @inline.Reference],
  defer_links : Bool,
) -> (Array[@ast.Block], Int32) {
  let lines = @text.split_lines(text)
  let starts : Array[Int32] = []
  let mut offset = 0
  for line in lines {
    starts.push(offset)
    offset = offset + line.length()
  }
  let parser = @block.BlockParser::new(flavor, refs)
  for line in lines {
    parser.process_line(line)
  }
  let mut stop = -1
  let mut cut = text.length()
  let mut child = parser.tree.nodes[parser.root].first_child
  while child >= 0 {
    let node = parser.tree.nodes[child]
    if node.open {
      stop = child
      cut = starts[node.start_line]
      break
    }
    if defer_links && block_mentions_bracket(text, starts, node, parser) {
      stop = child
      cut = starts[node.start_line]
      break
    }
    child = node.next
  }
  let blocks = @ext.promote_alerts(
    @block.build_blocks(parser.tree, parser.refs, flavor, parser.root, stop),
    flavor,
  )
  (blocks, cut)
}

///|
fn block_mentions_bracket(
  text : String,
  starts : Array[Int32],
  node : @block.TreeNode,
  parser : @block.BlockParser,
) -> Bool {
  let start = starts[node.start_line]
  let end = if node.next >= 0 {
    starts[parser.tree.nodes[node.next].start_line]
  } else {
    text.length()
  }
  let mut i = start
  let limit = if end > text.length() { text.length() } else { end }
  while i < limit {
    if @text.cu(text[:], i) == 0x5B {
      return true
    }
    i = i + 1
  }
  false
}
