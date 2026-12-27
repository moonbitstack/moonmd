// Pre-order traversal over blocks and inlines.

///|
/// Visit every block in `blocks`, each container before its children.
pub fn walk_blocks(blocks : Array[Block], visit : (Node) -> Unit) -> Unit {
  for block in blocks {
    walk_block(block, visit)
  }
}

///|
/// Visit `block` and all descendants.
pub fn walk_block(block : Block, visit : (Node) -> Unit) -> Unit {
  visit(Block(block))
  match block {
    Heading(heading) => walk_inlines(heading.content, visit)
    Paragraph(content) => walk_inlines(content, visit)
    Quote(children) => walk_blocks(children, visit)
    Alert(alert) => walk_blocks(alert.blocks, visit)
    Directive(dir) => walk_blocks(dir.blocks, visit)
    Custom(custom) => walk_blocks(custom.blocks, visit)
    List(list) =>
      for item in list.items {
        walk_blocks(item.blocks, visit)
      }
    Table(table) => {
      for cell in table.head {
        walk_inlines(cell, visit)
      }
      for row in table.body {
        for cell in row {
          walk_inlines(cell, visit)
        }
      }
    }
    Footnote(footnote) => walk_blocks(footnote.blocks, visit)
    Code(_) | Html(_) | Break | Math(_) => ()
  }
}

///|
/// Visit every inline in `inlines`, each container before its children.
pub fn walk_inlines(inlines : Array[Inline], visit : (Node) -> Unit) -> Unit {
  for inline in inlines {
    visit(Inline(inline))
    match inline {
      Emphasis(children) | Strong(children) | Strike(children) =>
        walk_inlines(children, visit)
      Link(link) | Image(link) => walk_inlines(link.content, visit)
      Custom(custom) => walk_inlines(custom.content, visit)
      Text(_) | Code(_) | Html(_) | Break(_) | FootnoteRef(_) | Math(_) => ()
    }
  }
}
