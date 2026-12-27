///|
/// Render `blocks` back to Markdown.
pub fn render_markdown(blocks : Array[@ast.Block]) -> String {
  if blocks.is_empty() {
    return "\n"
  }
  let context = MarkdownContext::new()
  let out = StringBuilder()
  write_blocks(out, blocks, context, true)
  out.to_string()
}

///|
priv struct MarkdownContext {
  mut at_line_start : Bool
  /// Whether the line so far holds nothing but digits, which decides whether a
  /// following `.` or `)` would open an ordered list.
  mut digits_only : Bool
}

///|
fn MarkdownContext::new() -> MarkdownContext {
  { at_line_start: true, digits_only: false, }
}

///|
fn write_blocks(
  out : StringBuilder,
  blocks : Array[@ast.Block],
  context : MarkdownContext,
  separate : Bool,
) -> Unit {
  for i = 0; i < blocks.length(); i = i + 1 {
    write_block(out, blocks[i], context)
    // Blocks are separated by a blank line, which also keeps a list from
    // swallowing the paragraph after it. A tight list item keeps them together.
    if separate && i + 1 < blocks.length() {
      out.write_char('\n')
      context.at_line_start = true
    }
  }
}

///|
fn write_block(
  out : StringBuilder,
  block : @ast.Block,
  context : MarkdownContext,
) -> Unit {
  match block {
    @ast.Heading(heading) => {
      // A heading that spans lines can only be written as a setext heading, and
      // only levels one and two have that form.
      if heading.level <= 2 && has_soft_break(heading.content) {
        context.at_line_start = true
        write_inlines(out, heading.content, context, false)
        out.write_char('\n')
        let underline = if heading.level == 1 { "===" } else { "---" }
        out.write_string(underline)
        out.write_char('\n')
        context.at_line_start = true
        return
      }
      for _ in 0..<heading.level {
        out.write_char('#')
      }
      out.write_char(' ')
      context.at_line_start = false
      write_inlines(out, heading.content, context, false)
      out.write_char('\n')
      context.at_line_start = true
    }
    Paragraph(content) => {
      context.at_line_start = true
      write_inlines(out, content, context, false)
      out.write_char('\n')
      context.at_line_start = true
    }
    Code(code) => {
      let fence = block_fence(code.text, code.info)
      out.write_string(fence)
      out.write_string(code.info)
      out.write_char('\n')
      out.write_string(code.text)
      if code.text.length() > 0 &&
        @text.cu(code.text[:], code.text.length() - 1) != 0x0A {
        out.write_char('\n')
      }
      out.write_string(fence)
      out.write_char('\n')
      context.at_line_start = true
    }
    Quote(children) => {
      let inner = StringBuilder()
      write_blocks(inner, children, MarkdownContext::new(), true)
      let text = inner.to_string().trim_end(chars="\n"[:])
      let lines = split_written_lines(text.to_owned())
      if lines.length() == 0 {
        out.write_string(">\n")
        context.at_line_start = true
        return
      }
      for line in lines {
        if line.is_empty() {
          out.write_char('>')
        } else {
          out.write_string("> ")
          out.write_string(line)
        }
        out.write_char('\n')
      }
      context.at_line_start = true
    }
    List(list) => write_list(out, list, context)
    @ast.Table(table) => write_table(out, table, context)
    Html(html) => {
      out.write_string(html)
      if html.length() == 0 || @text.cu(html[:], html.length() - 1) != 0x0A {
        out.write_char('\n')
      }
      context.at_line_start = true
    }
    Break => {
      out.write_string("***\n")
      context.at_line_start = true
    }
    @ast.Footnote(footnote) => write_footnote(out, footnote, context)
    @ast.Alert(alert) => {
      out.write_string("> [!")
      out.write_string(alert.kind.name().to_upper())
      out.write_char(']')
      if !alert.title.is_empty() {
        out.write_char(' ')
        out.write_string(alert.title)
      }
      out.write_char('\n')
      let inner = StringBuilder()
      write_blocks(inner, alert.blocks, MarkdownContext::new(), true)
      for line in split_written_lines(inner.to_string()) {
        if line.is_empty() {
          out.write_string(">\n")
        } else {
          out.write_string("> ")
          out.write_string(line)
          out.write_char('\n')
        }
      }
      context.at_line_start = true
    }
    @ast.Math(tex) => {
      out.write_string("$$\n")
      out.write_string(tex)
      if !tex.is_empty() && !tex.has_suffix("\n") {
        out.write_char('\n')
      }
      out.write_string("$$\n")
      context.at_line_start = true
    }
    @ast.Directive(dir) => {
      out.write_string(":::")
      out.write_string(dir.name)
      if !dir.attrs.is_empty() {
        out.write_char('{')
        out.write_string(dir.attrs)
        out.write_char('}')
      }
      out.write_char('\n')
      if !dir.blocks.is_empty() {
        let inner = StringBuilder()
        write_blocks(inner, dir.blocks, MarkdownContext::new(), true)
        out.write_string(inner.to_string())
      } else if !dir.body.is_empty() {
        out.write_string(dir.body)
        if !dir.body.has_suffix("\n") {
          out.write_char('\n')
        }
      }
      out.write_string(":::\n")
      context.at_line_start = true
    }
    @ast.Custom(custom) => {
      out.write_string(":::")
      out.write_string(custom.kind)
      out.write_char('\n')
      if !custom.blocks.is_empty() {
        let inner = StringBuilder()
        write_blocks(inner, custom.blocks, MarkdownContext::new(), true)
        out.write_string(inner.to_string())
      } else if !custom.payload.is_empty() {
        out.write_string(custom.payload)
        if !custom.payload.has_suffix("\n") {
          out.write_char('\n')
        }
      }
      out.write_string(":::\n")
      context.at_line_start = true
    }
  }
}

///|
/// A footnote definition: its label, then its body indented under it. The
/// indentation is what keeps the body's blocks nested inside the definition
/// when the document is read again.
fn write_footnote(
  out : StringBuilder,
  footnote : @ast.Footnote,
  context : MarkdownContext,
) -> Unit {
  out.write_string("[^")
  out.write_string(footnote.label)
  out.write_string("]:\n")
  let inner = StringBuilder()
  write_blocks(inner, footnote.blocks, MarkdownContext::new(), true)
  let body = inner.to_string().trim_end(chars="\n"[:])
  for line in split_written_lines(body.to_owned()) {
    out.write_string("    ")
    out.write_string(line)
    out.write_char('\n')
  }
  context.at_line_start = true
}

///|
/// A fence longer than any run of backticks in the code, so the code cannot end
/// the block early.
fn code_fence(text : String, minimum : Int32) -> String {
  let mut longest = 0
  let mut run = 0
  for c in text {
    if c == '`' {
      run = run + 1
      if run > longest {
        longest = run
      }
    } else {
      run = 0
    }
  }
  let width = if longest < minimum { minimum } else { longest + 1 }
  let out = StringBuilder()
  for _ in 0..<width {
    out.write_char('`')
  }
  out.to_string()
}

///|
/// A fence for a block of code. A backtick fence may not carry a backtick in its
/// info string, so an info string holding one asks for tildes.
fn block_fence(text : String, info : String) -> String {
  let fence_char = if info.contains_char('`') { '~' } else { '`' }
  let mut longest = 0
  let mut run = 0
  for c in text {
    if c == fence_char {
      run = run + 1
      if run > longest {
        longest = run
      }
    } else {
      run = 0
    }
  }
  let width = if longest < 3 { 3 } else { longest + 1 }
  let out = StringBuilder()
  for _ in 0..<width {
    out.write_char(fence_char)
  }
  out.to_string()
}

///|
fn split_written_lines(text : String) -> Array[String] {
  let lines : Array[String] = []
  let n = text.length()
  let mut start = 0
  let mut i = 0
  while i < n {
    if @text.cu(text[:], i) == 0x0A {
      lines.push(text.clamped_view(start~, end=i).to_owned())
      start = i + 1
    }
    i = i + 1
  }
  if start < n {
    lines.push(text.clamped_view(start~, end=n).to_owned())
  }
  lines
}

///|
/// Write a list: the marker, then the item's blocks indented to the width of
/// the marker.
fn write_list(
  out : StringBuilder,
  list : @ast.ListBlock,
  context : MarkdownContext,
) -> Unit {
  let mut number = match list.kind {
    Ordered(start, _) => start
    Bullet(_) => 1
  }
  for index = 0; index < list.items.length(); index = index + 1 {
    let item = list.items[index]
    let marker = match list.kind {
      Bullet(marker) => marker.to_string() + " "
      Ordered(_, delimiter) => number.to_string() + delimiter.to_string() + " "
    }
    number = number + 1
    let inner = StringBuilder()
    let inner_context = MarkdownContext::new()
    match item.task {
      Checked => inner.write_string("[x] ")
      Unchecked => inner.write_string("[ ] ")
      Plain => ()
    }
    inner_context.at_line_start = false
    write_blocks(inner, item.blocks, inner_context, !list.tight)
    let text = inner.to_string().trim_end(chars="\n"[:])
    let lines = if text.is_empty() {
      [""]
    } else {
      split_written_lines(text.to_owned())
    }
    let indent = StringBuilder()
    for _ in 0..<marker.length() {
      indent.write_char(' ')
    }
    let indent_string = indent.to_string()
    for i = 0; i < lines.length(); i = i + 1 {
      if i == 0 {
        out.write_string(marker)
      } else {
        out.write_string(indent_string)
      }
      out.write_string(lines[i])
      out.write_char('\n')
    }
    if list.tight && index + 1 < list.items.length() {
      continue
    }
    if index + 1 < list.items.length() {
      out.write_char('\n')
    }
  }
  context.at_line_start = true
}

///|
fn write_table(
  out : StringBuilder,
  table : @ast.Table,
  context : MarkdownContext,
) -> Unit {
  let columns = table.align.length()
  write_table_row(out, table.head, context)
  let delimiter = StringBuilder()
  delimiter.write_char('|')
  for i = 0; i < columns; i = i + 1 {
    delimiter.write_char(' ')
    match table.align[i] {
      Left => delimiter.write_string(":---")
      Center => delimiter.write_string(":---:")
      Right => delimiter.write_string("---:")
      Default => delimiter.write_string("---")
    }
    delimiter.write_string(" |")
  }
  out.write_string(delimiter.to_string())
  out.write_char('\n')
  for row in table.body {
    write_table_row(out, row, context)
  }
  context.at_line_start = true
}

///|
fn write_table_row(
  out : StringBuilder,
  cells : Array[Array[@ast.Inline]],
  context : MarkdownContext,
) -> Unit {
  out.write_char('|')
  for cell in cells {
    out.write_char(' ')
    let cell_text = StringBuilder()
    let cell_context = MarkdownContext::new()
    write_inlines(cell_text, cell, cell_context, true)
    out.write_string(cell_text.to_string())
    out.write_string(" |")
  }
  out.write_char('\n')
  context.at_line_start = true
}

///|
/// Characters that would start something else wherever they appear.
