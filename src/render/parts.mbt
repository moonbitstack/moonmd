///|
fn render_footnote(
  out : HtmlOut,
  footnote : @ast.Footnote,
  flavor : @ast.Flavor,
  permit_html : Bool,
) -> Unit {
  out.put_string("<li id=\"fn-")
  @text.write_href_escaped(out.buf, footnote.label[:])
  out.put_string("\">\n")
  let blocks = footnote.blocks
  let mut backref_written = false
  let mut i = 0
  for block in blocks {
    let is_last = i == blocks.length() - 1
    if is_last {
      match block {
        // The backref goes inside the last paragraph, the way a paragraph at
        // the end of a footnote reads.
        Paragraph(content) => {
          out.cr()
          out.put_string("<p>")
          render_inlines(out, content, flavor, permit_html, false, false)
          out.put_char(' ')
          write_footnote_backref(out, footnote)
          out.put_string("</p>\n")
          backref_written = true
        }
        _ => render_block(out, block, flavor, permit_html, false)
      }
    } else {
      render_block(out, block, flavor, permit_html, false)
    }
    i = i + 1
  }
  if !backref_written {
    // The body does not end in a paragraph, so the backref stands alone.
    write_footnote_backref(out, footnote)
    out.put_char('\n')
  }
  out.put_string("</li>\n")
}

///|
/// The links back to the references a footnote is reached from.
fn write_footnote_backref(out : HtmlOut, footnote : @ast.Footnote) -> Unit {
  out.put_string("<a href=\"#fnref-")
  @text.write_href_escaped(out.buf, footnote.label[:])
  out.put_string(
    "\" class=\"footnote-backref\" data-footnote-backref data-footnote-backref-idx=\"",
  )
  out.put_string(footnote.number.to_string())
  out.put_string("\" aria-label=\"Back to reference ")
  out.put_string(footnote.number.to_string())
  out.put_string("\">↩</a>")
  for i = 2; i <= footnote.backrefs; i = i + 1 {
    out.put_string(" <a href=\"#fnref-")
    @text.write_href_escaped(out.buf, footnote.label[:])
    out.put_string("-")
    out.put_string(i.to_string())
    out.put_string(
      "\" class=\"footnote-backref\" data-footnote-backref data-footnote-backref-idx=\"",
    )
    out.put_string(footnote.number.to_string())
    out.put_string("-")
    out.put_string(i.to_string())
    out.put_string("\" aria-label=\"Back to reference ")
    out.put_string(footnote.number.to_string())
    out.put_string("-")
    out.put_string(i.to_string())
    out.put_string("\">↩<sup class=\"footnote-ref\">")
    out.put_string(i.to_string())
    out.put_string("</sup></a>")
  }
}

///|
fn render_list(
  out : HtmlOut,
  list : @ast.ListBlock,
  flavor : @ast.Flavor,
  permit_html : Bool,
) -> Unit {
  match list.kind {
    Bullet(_) => {
      out.cr()
      out.put_string("<ul>\n")
    }
    Ordered(start, _) => {
      out.cr()
      if start == 1 {
        out.put_string("<ol>\n")
      } else {
        out.put_string("<ol start=\"")
        out.put_string(start.to_string())
        out.put_string("\">\n")
      }
    }
  }
  for item in list.items {
    out.cr()
    out.put_string("<li>")
    match item.task {
      Checked => {
        out.put_string("<input type=\"checkbox\" checked=\"\" disabled=\"\"")
        out.put(out.void_end())
        out.put_string(" ")
      }
      Unchecked => {
        out.put_string("<input type=\"checkbox\" disabled=\"\"")
        out.put(out.void_end())
        out.put_string(" ")
      }
      Plain => ()
    }
    render_blocks(out, item.blocks, flavor, permit_html, list.tight)
    out.put_string("</li>\n")
  }
  match list.kind {
    Bullet(_) => out.put_string("</ul>\n")
    Ordered(_, _) => out.put_string("</ol>\n")
  }
}

///|
fn render_table(
  out : HtmlOut,
  table : @ast.Table,
  flavor : @ast.Flavor,
  permit_html : Bool,
) -> Unit {
  out.cr()
  out.put_string("<table>")
  out.cr()
  out.put_string("<thead>")
  out.cr()
  out.put_string("<tr>")
  let mut column = 0
  for cell in table.head {
    out.cr()
    out.put_string("<th")
    render_align(out, table.align, column)
    out.put_string(">")
    render_inlines(out, cell, flavor, permit_html, false, false)
    out.put_string("</th>")
    column = column + 1
  }
  out.cr()
  out.put_string("</tr>")
  out.cr()
  out.put_string("</thead>")
  if table.body.length() > 0 {
    out.cr()
    out.put_string("<tbody>")
    for row in table.body {
      out.cr()
      out.put_string("<tr>")
      let mut i = 0
      for cell in row {
        out.cr()
        out.put_string("<td")
        render_align(out, table.align, i)
        out.put_string(">")
        render_inlines(out, cell, flavor, permit_html, false, false)
        out.put_string("</td>")
        i = i + 1
      }
      out.cr()
      out.put_string("</tr>")
    }
    out.cr()
    out.put_string("</tbody>")
  }
  out.cr()
  out.put_string("</table>")
  out.cr()
}

///|
fn render_align(
  out : HtmlOut,
  align : Array[@ast.Align],
  column : Int32,
) -> Unit {
  if column >= align.length() {
    return
  }
  match align[column] {
    Left => out.put_string(" align=\"left\"")
    Center => out.put_string(" align=\"center\"")
    Right => out.put_string(" align=\"right\"")
    Default => ()
  }
}

///|
