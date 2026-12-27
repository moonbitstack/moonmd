// Tests for v0.4.0 capabilities: Flavor/FormatStyle/SanitizePolicy resolve,
// parse_checked limits, GitHub Alerts, math, directives, frontmatter, TOC,
// Stream::preview, pull_events, heading_ids, sanitize_html, format, plain_text,
// and open plugin rules/renderer.

///|
test "Flavor::resolve uses moonknob three-layer precedence" {
  let cfg = @moonmd.Flavor::resolve(
    preset=@moonmd.commonmark,
    tables=true,
    alerts=true,
  )
  let resolved = @moonmd.Flavor::resolve(
    preset=@moonmd.commonmark,
    config=cfg,
    tables=false,
    math=true,
  )
  assert_eq(resolved.tables, false)
  assert_eq(resolved.alerts, true)
  assert_eq(resolved.math, true)
}

///|
test "parse_checked enforces max_bytes and max_depth" {
  let small = @moonmd.Flavor::resolve(max_bytes=5)
  let mut got_large = false
  try {
    let _ = @moonmd.parse_checked("hello world"[:], flavor=small)
  } catch {
    TooLarge(size=_, limit=5) => got_large = true
    _ => ()
  }
  assert_true(got_large)

  let deep = "> ".repeat(200) + "leaf\n"
  let shallow = @moonmd.Flavor::resolve(max_depth=32)
  let mut got_deep = false
  try {
    let _ = @moonmd.parse_checked(deep[:], flavor=shallow)
  } catch {
    TooDeep(depth=_, limit=32) => got_deep = true
    _ => ()
  }
  assert_true(got_deep)

  // Non-raising parse survives 1000 nested blockquotes without stack overflow.
  let extreme = "> ".repeat(1000) + "safe\n"
  let doc = @moonmd.parse(extreme[:])
  assert_true(doc.blocks().length() >= 1)
}

///|
test "GitHub Alerts parse, render HTML, and round-trip Markdown" {
  let src =
    #|> [!NOTE]
    #|> Helpful context.
    #|
    #|> [!warning] Watch Out
    #|> Check your config.
    #|
    #|> [!TIP]
    #|> Fast shortcut.
    #|
    #|> [!IMPORTANT]
    #|> Required step.
    #|
    #|> [!CAUTION]
    #|> Destructive action.
    #|
    #|> Just a normal quote.
  let doc = @moonmd.parse(src[:])
  let blocks = doc.blocks()
  assert_eq(blocks.length(), 6)
  match blocks[0] {
    Alert(a) => assert_eq(a.kind.name(), "note")
    _ => fail("expected note alert")
  }
  match blocks[1] {
    Alert(a) => {
      assert_eq(a.kind.name(), "warning")
      assert_eq(a.title, "Watch Out")
    }
    _ => fail("expected warning alert with custom title")
  }
  match blocks[5] {
    Quote(_) => ()
    _ => fail("expected plain quote")
  }
  let html = doc.html(safe=false)
  assert_true(html.contains("markdown-alert-note"))
  assert_true(html.contains("markdown-alert-warning"))
  assert_true(html.contains("Watch Out"))
  assert_true(html.contains("markdown-alert-tip"))
  assert_true(html.contains("markdown-alert-important"))
  assert_true(html.contains("markdown-alert-caution"))
  assert_true(html.contains("<blockquote>"))
  let md = doc.markdown()
  assert_true(md.contains("> [!NOTE]"))
  assert_true(md.contains("> [!WARNING] Watch Out"))
}

///|
test "inline math guards currency and prevents emphasis corruption" {
  let doc = @moonmd.parse("Formula $a_1 * b_2$ costs $5 and $10.\n"[:])
  let html = doc.html(safe=false)
  assert_true(
    html.contains("<span class=\"math math-inline\">a_1 * b_2</span>"),
  )
  assert_false(html.contains("<em>"))
  assert_true(html.contains("$5 and $10"))
}

///|
test "block math, fenced math, directives, and mermaid helper" {
  let src =
    #|$$
    #|E = mc^2
    #|$$
    #|
    #|```math
    #|a^2 + b^2 = c^2
    #|```
    #|
    #|:::callout{level=info}
    #|Inside **directive**.
    #|:::
    #|
    #|```mermaid
    #|graph LR; A-->B
    #|```
  let doc = @moonmd.parse(src[:])
  assert_eq(doc.blocks().length(), 4)
  match doc.blocks()[0] {
    Math(tex) => assert_true(tex.contains("E = mc^2"))
    _ => fail("expected block math")
  }
  match doc.blocks()[1] {
    Math(tex) => assert_true(tex.contains("a^2 + b^2 = c^2"))
    _ => fail("expected fenced math")
  }
  match doc.blocks()[2] {
    Directive(d) => {
      assert_eq(d.name, "callout")
      assert_eq(d.attrs, "level=info")
      assert_eq(d.blocks.length(), 1)
    }
    _ => fail("expected directive")
  }
  match doc.blocks()[3] {
    Code(c) => assert_true(@moonmd.is_mermaid(c))
    _ => fail("expected mermaid code block")
  }
}

///|
test "extract_frontmatter detects YAML, TOML, and JSON" {
  let (y, yr) = @moonmd.extract_frontmatter("---\ntitle: Hi\n---\n# Body\n"[:])
  match y {
    Some(fm) => {
      assert_true(fm.kind is Yaml)
      assert_eq(fm.raw, "title: Hi\n")
      assert_eq(fm.span.first, 1)
      assert_eq(fm.span.last, 3)
      assert_eq(yr.to_owned(), "# Body\n")
    }
    None => fail("expected yaml frontmatter")
  }
  let (t, _) = @moonmd.extract_frontmatter(
    "+++\ntitle = \"Hi\"\n+++\nBody\n"[:],
  )
  match t {
    Some(fm) => assert_true(fm.kind is Toml)
    None => fail("expected toml frontmatter")
  }
  let (j, jr) = @moonmd.extract_frontmatter("{\"title\":\"Hi\"}\n# Body\n"[:])
  match j {
    Some(fm) => {
      assert_true(fm.kind is Json)
      assert_eq(jr.to_owned(), "# Body\n")
    }
    None => fail("expected json frontmatter")
  }
  let (none_fm, _) = @moonmd.extract_frontmatter("---\nNo closing fence\n"[:])
  assert_true(none_fm is None)
}

///|
test "slugify, toc deduplication, heading_ids, and links extraction" {
  let src =
    #|# Hello World
    #|
    #|## API
    #|
    #|## API
    #|
    #|## 中文 标题!
    #|
    #|See [Docs](https://example.com "Ex") and ![Logo](/logo.png).
  let doc = @moonmd.parse(src[:])
  let toc = doc.toc()
  assert_eq(toc.length(), 4)
  assert_eq(toc[0].slug, "hello-world")
  assert_eq(toc[1].slug, "api")
  assert_eq(toc[2].slug, "api-1")
  assert_eq(toc[3].slug, "中文-标题")

  let html = doc.html(heading_ids=true)
  assert_true(html.contains("<h1 id=\"hello-world\">"))
  assert_true(html.contains("<h2 id=\"api\">"))
  assert_true(html.contains("<h2 id=\"api-1\">"))

  let links = doc.links()
  assert_eq(links.length(), 2)
  assert_eq(links[0].dest, "https://example.com")
  assert_false(links[0].is_image)
  assert_true(links[1].is_image)
  assert_eq(links[1].text, "Logo")
}

///|
test "Stream::preview auto-closes dangling fences and inline markers" {
  let stream = @moonmd.Stream::new()
  let _ = stream.feed("```moonbit\nlet x = 1"[:])
  match stream.preview() {
    Some(Code(c)) => {
      assert_eq(c.info, "moonbit")
      assert_true(c.text.contains("let x = 1"))
    }
    _ => fail("expected auto-closed code fence preview")
  }
  let _ = stream.feed("\n```\n"[:])
  let _ = stream.feed("Streaming **bold"[:])
  match stream.preview() {
    Some(Paragraph(xs)) => assert_true(xs.length() >= 2)
    _ => fail("expected auto-closed bold preview")
  }
  let _ = stream.finish()
  assert_true(stream.preview() is None)
}

///|
test "pull_events yields balanced Start/End events" {
  let events = @moonmd.pull_events("# Title\n\nHello *world*!\n"[:]).to_array()
  let mut balance = 0
  let mut saw_text = false
  for ev in events {
    match ev {
      Start(_) => balance = balance + 1
      End(_) => balance = balance - 1
      Text(t) => if t.contains("Title") { saw_text = true }
      _ => ()
    }
  }
  assert_eq(balance, 0)
  assert_true(saw_text)
}

///|
test "sanitize_html blocks XSS bypasses and hardens links/ids" {
  assert_false(@moonmd.is_safe_uri("&#106;avascript:alert(1)"[:]))
  assert_false(@moonmd.is_safe_uri("java\tscript:alert(1)"[:]))
  assert_false(@moonmd.is_safe_uri("data:text/html,<script>x</script>"[:]))
  assert_true(@moonmd.is_safe_uri("https://example.com/a"[:]))
  assert_true(@moonmd.is_safe_uri("#local-anchor"[:]))

  let dirty = "<script>alert(1)</script><p id=\"top\" onclick=\"evil()\"><a href=\"&#106;avascript:alert(1)\">bad</a><a href=\"https://example.com\">ok</a><img src=\"x\" onerror=\"alert(1)\"></p>"
  let clean = @moonmd.sanitize_html(dirty[:])
  assert_false(clean.contains("script"))
  assert_false(clean.contains("onclick"))
  assert_false(clean.contains("onerror"))
  assert_false(clean.contains("javascript"))
  assert_true(clean.contains("id=\"user-content-top\""))
  assert_true(clean.contains("rel=\"noopener noreferrer\""))
}

///|
test "format aligns GFM tables, renumbers lists, and plain_text strips markup" {
  let messy =
    #|| a | longer |
    #|:-|-:|
    #|| x | 1 |
    #|
    #|5. first
    #|9. second
    #|
    #|Hello **world** `code`.
  let doc = @moonmd.parse(messy[:])
  let formatted = doc.format()
  assert_true(formatted.contains("| a   | longer |"))
  assert_true(formatted.contains("5. first"))
  assert_true(formatted.contains("6. second"))
  // Semantic round-trip convergence
  let reparsed = @moonmd.parse(formatted[:])
  assert_eq(reparsed.html(safe=false), doc.html(safe=false))

  let plain = doc.plain_text()
  assert_true(plain.contains("Hello world code."))
  assert_false(plain.contains("**"))
  assert_false(plain.contains("`"))
}

///|
priv struct WikiRule {}

///|
impl @moonmd.InlineRule for WikiRule with fn name(_self) {
  "wiki"
}

///|
impl @moonmd.InlineRule for WikiRule with fn parse_inline(
  _self,
  input,
  pos,
  _flavor,
) {
  if pos + 4 <= input.length() &&
    input.at(pos) == '[' &&
    input.at(pos + 1) == '[' {
    let mut j = pos + 2
    while j + 1 < input.length() &&
          !(input.at(j) == ']' && input.at(j + 1) == ']') {
      j = j + 1
    }
    if j + 1 < input.length() {
      let target = input.clamped_view(start=pos + 2, end=j).to_owned()
      return Some(
        (
          @moonmd.Inline::Custom({
            kind: "wiki",
            payload: target,
            content: [@moonmd.Inline::Text(target)],
          }),
          j + 2 - pos,
        ),
      )
    }
  }
  None
}

///|
priv struct TagCountRenderer {}

///|
impl @moonmd.Renderer for TagCountRenderer with fn render_blocks(
  _self,
  blocks,
  _flavor,
) {
  "blocks=\{blocks.length()}"
}

///|
test "custom InlineRule and Renderer plugins work without modifying core" {
  let rules = @moonmd.RuleSet::new().add_inline(WikiRule::{ })
  let doc = @moonmd.parse("Read [[HomePage]] now.\n"[:], rules~)
  let html = doc.html(safe=false)
  assert_true(html.contains("<span class=\"custom-wiki\">HomePage</span>"))
  let out = doc.render_with(TagCountRenderer::{ })
  assert_eq(out, "blocks=1")
}
