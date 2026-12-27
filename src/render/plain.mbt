// Plain-text extractor for RAG indexing, search, and word counting.

///|
/// Render `blocks` as clean plain text with markup stripped.
pub fn render_plain_text(blocks : Array[@ast.Block]) -> String {
  let out = StringBuilder()
  plain_blocks(blocks, out)
  out.to_string()
}

///|
fn plain_blocks(blocks : Array[@ast.Block], out : StringBuilder) -> Unit {
  for i, blk in blocks {
    if i > 0 {
      out.write_char('\n')
    }
    match blk {
      Heading(h) => {
        @ext.plain_inlines(h.content, out)
        out.write_char('\n')
      }
      Paragraph(xs) => {
        @ext.plain_inlines(xs, out)
        out.write_char('\n')
      }
      Code(c) => {
        out.write_string(c.text)
        if !c.text.is_empty() && !c.text.has_suffix("\n") {
          out.write_char('\n')
        }
      }
      Math(tex) => {
        out.write_string(tex)
        if !tex.is_empty() && !tex.has_suffix("\n") {
          out.write_char('\n')
        }
      }
      Quote(children) => plain_blocks(children, out)
      Alert(alert) => {
        let title = if alert.title.is_empty() {
          alert.kind.default_title()
        } else {
          alert.title
        }
        out.write_string(title)
        out.write_char('\n')
        plain_blocks(alert.blocks, out)
      }
      Directive(d) => plain_blocks(d.blocks, out)
      Custom(c) => plain_blocks(c.blocks, out)
      List(list) =>
        for item in list.items {
          plain_blocks(item.blocks, out)
        }
      Table(table) => {
        for ci, cell in table.head {
          if ci > 0 {
            out.write_char(' ')
          }
          @ext.plain_inlines(cell, out)
        }
        out.write_char('\n')
        for row in table.body {
          for ci, cell in row {
            if ci > 0 {
              out.write_char(' ')
            }
            @ext.plain_inlines(cell, out)
          }
          out.write_char('\n')
        }
      }
      Footnote(f) => plain_blocks(f.blocks, out)
      Html(_) | Break => ()
    }
  }
}
