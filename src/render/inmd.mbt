///|
fn needs_escape(c : Char) -> Bool {
  match c {
    '\\'
    | '`'
    | '*'
    | '_'
    | '['
    | ']'
    | '<'
    | '>'
    | '&'
    | '#'
    | '~'
    | '|'
    | '!' => true
    _ => false
  }
}

///|
/// Characters that only matter at the start of a line, where they could open a
/// block.
fn needs_escape_at_line_start(c : Char) -> Bool {
  match c {
    '-' | '+' | '=' | '>' | '#' | '*' | '_' => true
    _ => false
  }
}

///|
fn has_soft_break(inlines : Array[@ast.Inline]) -> Bool {
  for inline in inlines {
    match inline {
      Break(Soft) => return true
      Emphasis(children) | Strong(children) | Strike(children) =>
        if has_soft_break(children) {
          return true
        }
      @ast.Link(link) | Image(link) =>
        if has_soft_break(link.content) {
          return true
        }
      _ => ()
    }
  }
  false
}

///|
fn write_inlines(
  out : StringBuilder,
  inlines : Array[@ast.Inline],
  context : MarkdownContext,
  in_table : Bool,
) -> Unit {
  for inline in inlines {
    write_inline(out, inline, context, in_table, '*', 0)
  }
}

///|
fn write_inline_children(
  out : StringBuilder,
  inlines : Array[@ast.Inline],
  context : MarkdownContext,
  in_table : Bool,
  enclosing : Char,
  level : Int32,
) -> Unit {
  for inline in inlines {
    write_inline(out, inline, context, in_table, enclosing, level)
  }
}

///|
fn write_inline(
  out : StringBuilder,
  inline : @ast.Inline,
  context : MarkdownContext,
  in_table : Bool,
  enclosing : Char,
  level : Int32,
) -> Unit {
  match inline {
    Text(text) => write_text(out, text, context, in_table)
    Code(code) => {
      let text = if in_table {
        code.replace_all(old="|"[:], new="\\|"[:])
      } else {
        code
      }
      let fence = code_fence(text, 1)
      let first = @text.cu(text[:], 0)
      let last = @text.cu(text[:], text.length() - 1)
      let padding = if text.length() == 0 {
        ""
      } else if first == 0x60 || last == 0x60 {
        " "
      } else if first == 0x20 && last == 0x20 && !@text.is_blank(text[:]) {
        " "
      } else {
        ""
      }
      out.write_string(fence)
      out.write_string(padding)
      out.write_string(text)
      out.write_string(padding)
      out.write_string(fence)
      context.at_line_start = false
    }
    Html(html) => {
      out.write_string(html)
      context.at_line_start = false
    }
    Emphasis(children) => {
      // Emphasis nested in emphasis of the same width needs the other
      // delimiter, or the two runs would read back as one of double width.
      let delim = if level == 1 && enclosing == '*' { '_' } else { '*' }
      out.write_char(delim)
      context.at_line_start = false
      write_inline_children(out, children, context, in_table, delim, 1)
      out.write_char(delim)
      context.at_line_start = false
    }
    Strong(children) => {
      // Two strong runs written next to each other read back as one run of
      // four, which is strong in strong: no other delimiter is needed.
      let delim = '*'
      out.write_char(delim)
      out.write_char(delim)
      context.at_line_start = false
      write_inline_children(out, children, context, in_table, delim, 2)
      out.write_char(delim)
      out.write_char(delim)
      context.at_line_start = false
    }
    Strike(children) => {
      out.write_string("~~")
      context.at_line_start = false
      write_inline_children(out, children, context, in_table, enclosing, level)
      out.write_string("~~")
      context.at_line_start = false
    }
    Break(Soft) => {
      out.write_char('\n')
      context.at_line_start = true
    }
    Break(Hard) => {
      out.write_string("\\\n")
      context.at_line_start = true
    }
    @ast.Link(link) => {
      out.write_char('[')
      context.at_line_start = false
      write_inline_children(
        out,
        link.content,
        context,
        in_table,
        enclosing,
        level,
      )
      out.write_string("](")
      out.write_string(write_destination(link.dest))
      if !link.title.is_empty() {
        out.write_string(" \"")
        out.write_string(link.title.replace_all(old="\""[:], new="\\\""[:]))
        out.write_char('"')
      }
      out.write_char(')')
      context.at_line_start = false
    }
    Image(image) => {
      out.write_string("![")
      context.at_line_start = false
      write_inline_children(
        out,
        image.content,
        context,
        in_table,
        enclosing,
        level,
      )
      out.write_string("](")
      out.write_string(write_destination(image.dest))
      if !image.title.is_empty() {
        out.write_string(" \"")
        out.write_string(image.title.replace_all(old="\""[:], new="\\\""[:]))
        out.write_char('"')
      }
      out.write_char(')')
      context.at_line_start = false
    }
    FootnoteRef(fnref) => {
      out.write_string("[^")
      out.write_string(fnref.label)
      out.write_char(']')
      context.at_line_start = false
    }
    Math(tex) => {
      out.write_char('$')
      out.write_string(tex)
      out.write_char('$')
      context.at_line_start = false
    }
    Custom(custom) => {
      if !custom.content.is_empty() {
        write_inline_children(
          out,
          custom.content,
          context,
          in_table,
          enclosing,
          level,
        )
      } else {
        out.write_string(custom.payload)
      }
      context.at_line_start = false
    }
  }
}

///|
/// A link destination, in angle brackets when it holds a space or would confuse
/// the parser as written.
fn write_destination(destination : String) -> String {
  let needs_angles = destination.is_empty() ||
    destination.contains_any(chars=" <>"[:]) ||
    has_unbalanced_parens(destination)
  let buf = StringBuilder()
  if needs_angles {
    buf.write_char('<')
  }
  let text = destination[:]
  let n = text.length()
  let mut i = 0
  while i < n {
    let c = @text.char_at(text, i)
    if c == '\\' || (needs_angles && (c == '<' || c == '>')) {
      buf.write_char('\\')
    }
    buf.write_char(c)
    i = i + c.utf16_len()
  }
  if needs_angles {
    buf.write_char('>')
  }
  buf.to_string()
}

///|
fn has_unbalanced_parens(destination : String) -> Bool {
  let mut depth = 0
  for c in destination {
    if c == '(' {
      depth = depth + 1
    } else if c == ')' {
      depth = depth - 1
      if depth < 0 {
        return true
      }
    }
  }
  depth != 0
}

///|
/// Write text, escaping whatever could be read as markup. Escaping is always
/// safe: a backslash in front of ASCII punctuation renders the punctuation.
fn write_text(
  out : StringBuilder,
  text : String,
  context : MarkdownContext,
  in_table : Bool,
) -> Unit {
  let _ = in_table
  let n = text.length()
  let mut i = 0
  while i < n {
    let c = @text.char_at(text, i)
    let at_start = context.at_line_start
    let escape_for_line = at_start && needs_escape_at_line_start(c)
    let escape_for_digits = context.digits_only && (c == '.' || c == ')')
    if c == '\n' {
      out.write_string("&#10;")
      context.at_line_start = true
      context.digits_only = false
      i = i + 1
      continue
    }
    if c == '\t' && at_start {
      out.write_string("&#9;")
      context.at_line_start = false
      context.digits_only = false
      i = i + 1
      continue
    }
    if needs_escape(c) || escape_for_line || escape_for_digits {
      out.write_char('\\')
      out.write_char(c)
    } else {
      out.write_char(c)
    }
    if c >= '0' && c <= '9' {
      if at_start {
        context.at_line_start = false
        context.digits_only = true
      }
    } else if c != ' ' && c != '\t' {
      context.at_line_start = false
      context.digits_only = false
    }
    i = i + c.utf16_len()
  }
}
