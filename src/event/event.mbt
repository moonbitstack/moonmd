// Pull-based Markdown event iterator (`MdEvent`, `Tag`, `pull_events`).

///|
/// Structural open/close tags emitted around container nodes.
pub(all) enum Tag {
  Heading(Int32)
  Paragraph
  CodeBlock(String)
  Quote
  Alert(@ast.AlertKind, String)
  Directive(String, String)
  List(@ast.ListKind, Bool)
  Item(@ast.Task)
  Table(Array[@ast.Align])
  TableHead
  TableRow
  TableCell
  Emphasis
  Strong
  Strike
  Link(String, String)
  Image(String, String)
  Footnote(@ast.Footnote)
  CustomBlock(String, String)
  CustomInline(String, String)
}

///|
/// A single event yielded by `pull_events`.
pub(all) enum MdEvent {
  Start(Tag)
  End(Tag)
  Text(String)
  Code(String)
  Math(String, Bool)
  Html(String)
  SoftBreak
  HardBreak
  Rule
  TaskMarker(@ast.Task)
  FootnoteRef(@ast.FootnoteRef)
}

///|
/// Convert a block slice into a flat event sequence.
pub fn events_of(blocks : Array[@ast.Block]) -> Array[MdEvent] {
  let out : Array[MdEvent] = []
  emit_blocks(blocks, out)
  out
}

///|
/// Parse `text` and yield pull events as an `Iter[MdEvent]`.
pub fn pull_events(
  text : StringView,
  flavor~ : @ast.Flavor = @ast.gfm,
) -> Iter[MdEvent] {
  let normalized = @text.normalize_input(text)
  let lines = @text.split_lines(normalized)
  let refs : Map[String, @inline.Reference] = Map([])
  let (raw_blocks, _) = @block.parse_lines(lines, flavor, refs)
  let settled = @block.settle_footnotes(raw_blocks, flavor)
  events_of(settled).iter()
}

///|
fn emit_blocks(blocks : Array[@ast.Block], out : Array[MdEvent]) -> Unit {
  for blk in blocks {
    match blk {
      Heading(h) => {
        let tag : Tag = Heading(h.level)
        out.push(Start(tag))
        emit_inlines(h.content, out)
        out.push(End(tag))
      }
      Paragraph(xs) => {
        let tag : Tag = Paragraph
        out.push(Start(tag))
        emit_inlines(xs, out)
        out.push(End(tag))
      }
      Code(c) => {
        let tag : Tag = CodeBlock(c.info)
        out.push(Start(tag))
        out.push(Text(c.text))
        out.push(End(tag))
      }
      Quote(children) => {
        let tag : Tag = Quote
        out.push(Start(tag))
        emit_blocks(children, out)
        out.push(End(tag))
      }
      Alert(a) => {
        let tag : Tag = Alert(a.kind, a.title)
        out.push(Start(tag))
        emit_blocks(a.blocks, out)
        out.push(End(tag))
      }
      Directive(d) => {
        let tag : Tag = Directive(d.name, d.attrs)
        out.push(Start(tag))
        emit_blocks(d.blocks, out)
        out.push(End(tag))
      }
      List(list) => {
        let tag : Tag = List(list.kind, list.tight)
        out.push(Start(tag))
        for item in list.items {
          let itag : Tag = Item(item.task)
          out.push(Start(itag))
          match item.task {
            Unchecked | Checked => out.push(TaskMarker(item.task))
            Plain => ()
          }
          emit_blocks(item.blocks, out)
          out.push(End(itag))
        }
        out.push(End(tag))
      }
      Table(table) => {
        let ttag : Tag = Table(table.align)
        out.push(Start(ttag))
        let htag : Tag = TableHead
        out.push(Start(htag))
        for cell in table.head {
          let ctag : Tag = TableCell
          out.push(Start(ctag))
          emit_inlines(cell, out)
          out.push(End(ctag))
        }
        out.push(End(htag))
        for row in table.body {
          let rtag : Tag = TableRow
          out.push(Start(rtag))
          for cell in row {
            let ctag : Tag = TableCell
            out.push(Start(ctag))
            emit_inlines(cell, out)
            out.push(End(ctag))
          }
          out.push(End(rtag))
        }
        out.push(End(ttag))
      }
      Html(h) => out.push(Html(h))
      Break => out.push(Rule)
      Math(tex) => out.push(Math(tex, true))
      Footnote(f) => {
        let tag : Tag = Footnote(f)
        out.push(Start(tag))
        emit_blocks(f.blocks, out)
        out.push(End(tag))
      }
      Custom(c) => {
        let tag : Tag = CustomBlock(c.kind, c.payload)
        out.push(Start(tag))
        emit_blocks(c.blocks, out)
        out.push(End(tag))
      }
    }
  }
}

///|
fn emit_inlines(inlines : Array[@ast.Inline], out : Array[MdEvent]) -> Unit {
  for inl in inlines {
    match inl {
      Text(t) => out.push(Text(t))
      Code(c) => out.push(Code(c))
      Math(tex) => out.push(Math(tex, false))
      Html(h) => out.push(Html(h))
      Break(Soft) => out.push(SoftBreak)
      Break(Hard) => out.push(HardBreak)
      FootnoteRef(r) => out.push(FootnoteRef(r))
      Emphasis(xs) => {
        let tag : Tag = Emphasis
        out.push(Start(tag))
        emit_inlines(xs, out)
        out.push(End(tag))
      }
      Strong(xs) => {
        let tag : Tag = Strong
        out.push(Start(tag))
        emit_inlines(xs, out)
        out.push(End(tag))
      }
      Strike(xs) => {
        let tag : Tag = Strike
        out.push(Start(tag))
        emit_inlines(xs, out)
        out.push(End(tag))
      }
      Link(link) => {
        let tag : Tag = Link(link.dest, link.title)
        out.push(Start(tag))
        emit_inlines(link.content, out)
        out.push(End(tag))
      }
      Image(link) => {
        let tag : Tag = Image(link.dest, link.title)
        out.push(Start(tag))
        emit_inlines(link.content, out)
        out.push(End(tag))
      }
      Custom(c) => {
        let tag : Tag = CustomInline(c.kind, c.payload)
        out.push(Start(tag))
        emit_inlines(c.content, out)
        out.push(End(tag))
      }
    }
  }
}
