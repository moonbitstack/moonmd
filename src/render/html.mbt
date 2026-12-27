///|
/// Render `blocks` to HTML5.
pub fn render_html(
  blocks : Array[@ast.Block],
  flavor : @ast.Flavor,
  safe~ : Bool = true,
  xhtml~ : Bool = true,
  heading_ids~ : Bool = false,
) -> String {
  let out = HtmlOut::new(xhtml, heading_ids~)
  let first_footnote = find_footnotes_start(blocks)
  render_blocks(out, blocks[0:first_footnote], flavor, !safe, false)
  if first_footnote < blocks.length() {
    out.cr()
    out.put_string("<section class=\"footnotes\" data-footnotes>\n<ol>\n")
    render_blocks(
      out,
      blocks[first_footnote:blocks.length()],
      flavor,
      !safe,
      false,
    )
    out.put_string("</ol>\n</section>\n")
  }
  out.buf.to_string()
}

///|
fn find_footnotes_start(blocks : Array[@ast.Block]) -> Int32 {
  let mut i = blocks.length() - 1
  while i >= 0 {
    match blocks[i] {
      @ast.Footnote(_) => i = i - 1
      _ => break
    }
  }
  i + 1
}

///|
/// A buffer that knows whether it is at the start of a line, which is what the
/// blank line rules of the output are written in terms of.
priv struct HtmlOut {
  buf : StringBuilder
  mut at_line_start : Bool
  xhtml : Bool
  heading_ids : Bool
  slug_seen : Map[String, Int32]
}

///|
fn HtmlOut::new(xhtml : Bool, heading_ids~ : Bool = false) -> HtmlOut {
  {
    buf: StringBuilder(),
    at_line_start: true,
    xhtml,
    heading_ids,
    slug_seen: Map([]),
  }
}

///|
/// The end of an element that carries nothing: ` />` or `>`.
fn HtmlOut::void_end(self : HtmlOut) -> StringView {
  if self.xhtml {
    " />"[:]
  } else {
    ">"[:]
  }
}

///|
fn HtmlOut::put(self : HtmlOut, text : StringView) -> Unit {
  self.buf.write_view(text)
  if text.length() > 0 {
    self.at_line_start = @text.cu(text, text.length() - 1) == 0x0A
  }
}

///|
fn HtmlOut::put_string(self : HtmlOut, text : String) -> Unit {
  self.put(text[:])
}

///|
fn HtmlOut::put_char(self : HtmlOut, c : Char) -> Unit {
  self.buf.write_char(c)
  self.at_line_start = c == '\n'
}

///|
/// Start a new line unless the output is already at one.
fn HtmlOut::cr(self : HtmlOut) -> Unit {
  if !self.at_line_start {
    self.buf.write_char('\n')
    self.at_line_start = true
  }
}

///|
fn HtmlOut::escaped(self : HtmlOut, text : StringView) -> Unit {
  @text.write_html_escaped(self.buf, text)
  if text.length() > 0 {
    self.at_line_start = @text.cu(text, text.length() - 1) == 0x0A
  }
}

///|
/// Whether the raw HTML at `start` opens one of the filtered tags.
let filtered_tags : Array[String] = [
  "title", "textarea", "style", "xmp", "iframe", "noembed", "noframes", "script",
  "plaintext",
]

///|
fn is_filtered_tag(text : StringView, start : Int32) -> Bool {
  for tag in filtered_tags {
    let tag_view : StringView = tag[:]
    let mut i = start + 1
    if @text.cu(text, i) == 0x2F {
      i = i + 1
    }
    let name_start = i
    let length = tag_view.length()
    if i + length > text.length() {
      continue
    }
    if text
      .clamped_view(start=name_start, end=name_start + length)
      .equal_ignore_ascii_case(tag_view) {
      let after = @text.cu(text, name_start + length)
      if after == 0x20 ||
        after == 0x09 ||
        after == 0x0A ||
        after == 0x0C ||
        after == 0x0D ||
        after == 0x3E {
        return true
      }
      if after == 0x2F && @text.cu(text, name_start + length + 1) == 0x3E {
        return true
      }
    }
  }
  false
}

///|
/// Write raw HTML, escaping the `<` of the tags the filter keeps out.
fn filtered_html(
  out : HtmlOut,
  text : StringView,
  flavor : @ast.Flavor,
) -> Unit {
  if !flavor.tag_filter {
    out.put(text)
    return
  }
  let pieces = StringBuilder()
  let n = text.length()
  let mut i = 0
  while i < n {
    let c = @text.char_at(text, i)
    if c == '<' && is_filtered_tag(text, i) {
      out.put(pieces.to_string()[:])
      pieces.reset()
      out.put_string("&lt;")
    } else {
      pieces.write_char(c)
    }
    i = i + c.utf16_len()
  }
  out.put(pieces.to_string()[:])
}

///|
fn render_blocks(
  out : HtmlOut,
  blocks : ArrayView[@ast.Block],
  flavor : @ast.Flavor,
  permit_html : Bool,
  tight : Bool,
) -> Unit {
  for block in blocks {
    render_block(out, block, flavor, permit_html, tight)
  }
}

///|
fn render_block(
  out : HtmlOut,
  block : @ast.Block,
  flavor : @ast.Flavor,
  permit_html : Bool,
  tight : Bool,
) -> Unit {
  match block {
    @ast.Heading(heading) => {
      out.cr()
      out.put_string("<h")
      out.put_char(Int32::unsafe_to_char(0x30 + heading.level))
      if out.heading_ids {
        let title = @ext.heading_plain_text(heading)
        let slug = @ext.unique_slug(title[:], out.slug_seen)
        out.put_string(" id=\"")
        out.escaped(slug[:])
        out.put_char('"')
      }
      out.put_char('>')
      render_inlines(out, heading.content, flavor, permit_html, false, false)
      out.put_string("</h")
      out.put_char(Int32::unsafe_to_char(0x30 + heading.level))
      out.put_string(">\n")
    }
    Paragraph(content) => {
      if !tight {
        out.cr()
        out.put_string("<p>")
      }
      render_inlines(out, content, flavor, permit_html, false, false)
      if !tight {
        out.put_string("</p>\n")
      }
    }
    Code(code) => {
      out.cr()
      if code.info.is_empty() {
        out.put_string("<pre><code>")
      } else {
        let info = code.info[:]
        let mut first_word = 0
        while first_word < info.length() &&
              !(@text.cu(info, first_word) == 0x20 ||
              @text.cu(info, first_word) == 0x09 ||
              @text.cu(info, first_word) == 0x0A ||
              @text.cu(info, first_word) == 0x0B ||
              @text.cu(info, first_word) == 0x0C ||
              @text.cu(info, first_word) == 0x0D) {
          first_word = first_word + 1
        }
        out.put_string("<pre><code class=\"language-")
        out.escaped(info.clamped_view(start=0, end=first_word))
        out.put_string("\">")
      }
      out.escaped(code.text[:])
      out.put_string("</code></pre>\n")
    }
    Quote(children) => {
      out.cr()
      out.put_string("<blockquote>\n")
      render_blocks(out, children, flavor, permit_html, false)
      out.cr()
      out.put_string("</blockquote>\n")
    }
    List(list) => render_list(out, list, flavor, permit_html)
    @ast.Table(table) => render_table(out, table, flavor, permit_html)
    Html(text) => {
      out.cr()
      if permit_html {
        filtered_html(out, text[:], flavor)
      } else {
        out.escaped(text[:])
      }
      out.cr()
    }
    Break => {
      out.cr()
      out.put_string("<hr")
      out.put(out.void_end())
      out.put_string("\n")
    }
    @ast.Footnote(footnote) =>
      render_footnote(out, footnote, flavor, permit_html)
    @ast.Alert(alert) => {
      let kind_name = alert.kind.name()
      let title = if alert.title.is_empty() {
        alert.kind.default_title()
      } else {
        alert.title
      }
      out.cr()
      out.put_string("<div class=\"markdown-alert markdown-alert-")
      out.put_string(kind_name)
      out.put_string("\">\n<p class=\"markdown-alert-title\">")
      out.escaped(title[:])
      out.put_string("</p>\n")
      render_blocks(out, alert.blocks, flavor, permit_html, false)
      out.cr()
      out.put_string("</div>\n")
    }
    @ast.Math(tex) => {
      out.cr()
      out.put_string("<div class=\"math math-display\">")
      out.escaped(tex[:])
      out.put_string("</div>\n")
    }
    @ast.Directive(dir) => {
      out.cr()
      out.put_string("<div class=\"directive directive-")
      out.escaped(dir.name[:])
      out.put_char('"')
      if !dir.attrs.is_empty() {
        out.put_string(" data-attrs=\"")
        out.escaped(dir.attrs[:])
        out.put_char('"')
      }
      out.put_string(">\n")
      render_blocks(out, dir.blocks, flavor, permit_html, false)
      out.cr()
      out.put_string("</div>\n")
    }
    @ast.Custom(custom) => {
      out.cr()
      out.put_string("<div class=\"custom-")
      out.escaped(custom.kind[:])
      out.put_string("\">")
      if !custom.blocks.is_empty() {
        out.put_char('\n')
        render_blocks(out, custom.blocks, flavor, permit_html, false)
        out.cr()
      } else {
        out.escaped(custom.payload[:])
      }
      out.put_string("</div>\n")
    }
  }
}

///|
/// One footnote: a list item whose last line carries the link back to the
/// reference it is reached from, and one more for every further reference to
/// the same footnote.
