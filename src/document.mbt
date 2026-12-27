// Parsed document facade and high-level rendering/extraction methods.

///|
/// A parsed document: the blocks in order, the flavor it was read with,
/// line spans for each top-level block, and source span.
struct Document {
  blocks : Array[Block]
  flavor : Flavor
  lines : Array[LineSpan]
  span : Span
}

///|
/// Assemble a document out of blocks, resolving footnote references against
/// definitions in the blocks.
pub fn Document::of_blocks(
  blocks : Array[Block],
  flavor~ : Flavor = flavor,
) -> Document {
  let settled = @block.settle_footnotes(blocks, flavor)
  { blocks: settled, flavor, lines: [], span: Span::empty(), }
}

///|
/// Internal constructor preserving source line spans across footnote
/// settlement.
fn Document::from_source(
  blocks : Array[Block],
  flavor : Flavor,
  lines : Array[LineSpan],
  source_len : Int32,
) -> Document {
  let settled = @block.settle_footnotes(blocks, flavor)
  let aligned = if flavor.footnotes {
    @block.realign_lines(blocks, settled, lines)
  } else {
    lines
  }
  let span : Span = {
    start_byte: 0,
    end_byte: source_len,
    start_line: 1,
    start_col: 1,
    end_line: if lines.is_empty() {
      1
    } else {
      lines[lines.length() - 1].last
    },
    end_col: 1,
  }
  { blocks: settled, flavor, lines: aligned, span, }
}

///|
/// The top level blocks of the document, in order.
pub fn Document::blocks(self : Document) -> Array[Block] {
  self.blocks
}

///|
/// The lines of the source each top level block was read from (1-based).
pub fn Document::lines(self : Document) -> Array[LineSpan] {
  self.lines
}

///|
/// Byte and line/column span covering the normalized source of this document.
pub fn Document::span(self : Document) -> Span {
  self.span
}

///|
/// The flavor this document was parsed with.
pub fn Document::flavor(self : Document) -> Flavor {
  self.flavor
}

///|
/// Render this document to HTML5.
pub fn Document::html(
  self : Document,
  safe~ : Bool = true,
  xhtml~ : Bool = true,
  heading_ids~ : Bool = false,
) -> String {
  @render.render_html(self.blocks, self.flavor, safe~, xhtml~, heading_ids~)
}

///|
/// Render this document back to Markdown.
pub fn Document::markdown(self : Document) -> String {
  @render.render_markdown(self.blocks)
}

///|
/// Format this document with Prettier-style table alignment and normalized
/// fences/lists.
pub fn Document::format(
  self : Document,
  style~ : FormatStyle = default_format,
) -> String {
  @render.format_markdown(self.blocks, style~)
}

///|
/// Extract plain text with markup stripped.
pub fn Document::plain_text(self : Document) -> String {
  @render.render_plain_text(self.blocks)
}

///|
/// Render this document through a custom `Renderer` backend.
pub fn Document::render_with(self : Document, renderer : &Renderer) -> String {
  renderer.render_blocks(self.blocks, self.flavor)
}

///|
/// Split `self` into heading-delimited sections.
pub fn Document::sections(self : Document) -> Array[Section] {
  @ext.sections_of(self.blocks, self.lines)
}

///|
/// Extract a deduplicated table of contents with GitHub-compatible heading
/// anchor slugs.
pub fn Document::toc(self : Document) -> Array[TocEntry] {
  @ext.toc_of(self.blocks, self.lines)
}

///|
/// Extract all links and images in document order.
pub fn Document::links(self : Document) -> Array[LinkRef] {
  @ext.links_of(self.blocks)
}

///|
/// Visit every node of the document in pre-order.
pub fn walk(document : Document, visit : (Node) -> Unit) -> Unit {
  @ast.walk_blocks(document.blocks(), visit)
}
