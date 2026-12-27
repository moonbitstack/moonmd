///|
fn render_inlines(
  out : HtmlOut,
  inlines : Array[@ast.Inline],
  flavor : @ast.Flavor,
  permit_html : Bool,
  plain : Bool,
  inside_strong : Bool,
) -> Unit {
  for inline in inlines {
    render_inline(out, inline, flavor, permit_html, plain, inside_strong)
  }
}

///|
fn render_inline(
  out : HtmlOut,
  inline : @ast.Inline,
  flavor : @ast.Flavor,
  permit_html : Bool,
  plain : Bool,
  inside_strong : Bool,
) -> Unit {
  match inline {
    Text(text) => out.escaped(text[:])
    Code(code) =>
      if plain {
        out.escaped(code[:])
      } else {
        out.put_string("<code>")
        out.escaped(code[:])
        out.put_string("</code>")
      }
    Html(html) =>
      if plain {
        out.escaped(html[:])
      } else if permit_html {
        filtered_html(out, html[:], flavor)
      } else {
        out.escaped(html[:])
      }
    Emphasis(children) =>
      if plain {
        render_inlines(out, children, flavor, permit_html, true, inside_strong)
      } else {
        out.put_string("<em>")
        render_inlines(out, children, flavor, permit_html, false, inside_strong)
        out.put_string("</em>")
      }
    Strong(children) =>
      if plain {
        render_inlines(out, children, flavor, permit_html, true, inside_strong)
      } else {
        out.put_string("<strong>")
        render_inlines(out, children, flavor, permit_html, false, true)
        out.put_string("</strong>")
      }
    Strike(children) =>
      if plain {
        render_inlines(out, children, flavor, permit_html, true, inside_strong)
      } else {
        out.put_string("<del>")
        render_inlines(out, children, flavor, permit_html, false, inside_strong)
        out.put_string("</del>")
      }
    Break(Soft) => if plain { out.put_char(' ') } else { out.put_char('\n') }
    Break(Hard) =>
      if plain {
        out.put_char(' ')
      } else {
        out.put_string("<br")
        out.put(out.void_end())
        out.put_string("\n")
      }
    @ast.Link(link) => {
      let dangerous = @text.is_dangerous_url(link.dest[:])
      if plain {
        render_inlines(
          out,
          link.content,
          flavor,
          permit_html,
          true,
          inside_strong,
        )
      } else if dangerous && !permit_html {
        // A destination that would run script keeps its text and loses its link.
        render_inlines(
          out,
          link.content,
          flavor,
          permit_html,
          false,
          inside_strong,
        )
      } else {
        out.put_string("<a href=\"")
        @text.write_href_escaped(out.buf, link.dest[:])
        if !link.title.is_empty() {
          out.put_string("\" title=\"")
          out.escaped(link.title[:])
        }
        out.put_string("\">")
        render_inlines(
          out,
          link.content,
          flavor,
          permit_html,
          false,
          inside_strong,
        )
        out.put_string("</a>")
      }
    }
    Image(image) => {
      let dangerous = @text.is_dangerous_url(image.dest[:])
      if plain {
        render_inlines(
          out,
          image.content,
          flavor,
          permit_html,
          true,
          inside_strong,
        )
      } else if dangerous && !permit_html {
        // Without a source there is nothing to show but the alternative text.
        render_inlines(
          out,
          image.content,
          flavor,
          permit_html,
          true,
          inside_strong,
        )
      } else {
        out.put_string("<img src=\"")
        @text.write_href_escaped(out.buf, image.dest[:])
        out.put_string("\" alt=\"")
        render_inlines(
          out,
          image.content,
          flavor,
          permit_html,
          true,
          inside_strong,
        )
        if !image.title.is_empty() {
          out.put_string("\" title=\"")
          out.escaped(image.title[:])
        }
        out.put_string("\"")
        out.put(out.void_end())
      }
    }
    FootnoteRef(fnref) =>
      if plain {
        out.escaped(fnref.label[:])
      } else {
        out.put_string("<sup class=\"footnote-ref\"><a href=\"#fn-")
        @text.write_href_escaped(out.buf, fnref.label[:])
        out.put_string("\" id=\"fnref-")
        @text.write_href_escaped(out.buf, fnref.label[:])
        if fnref.ref_ix > 1 {
          out.put_char('-')
          out.put_string(fnref.ref_ix.to_string())
        }
        out.put_string("\" data-footnote-ref>")
        out.put_string(fnref.number.to_string())
        out.put_string("</a></sup>")
      }
    Math(tex) =>
      if plain {
        out.escaped(tex[:])
      } else {
        out.put_string("<span class=\"math math-inline\">")
        out.escaped(tex[:])
        out.put_string("</span>")
      }
    Custom(custom) =>
      if plain {
        render_inlines(
          out,
          custom.content,
          flavor,
          permit_html,
          true,
          inside_strong,
        )
      } else {
        out.put_string("<span class=\"custom-")
        out.escaped(custom.kind[:])
        out.put_string("\">")
        if !custom.content.is_empty() {
          render_inlines(
            out,
            custom.content,
            flavor,
            permit_html,
            false,
            inside_strong,
          )
        } else {
          out.escaped(custom.payload[:])
        }
        out.put_string("</span>")
      }
  }
}
