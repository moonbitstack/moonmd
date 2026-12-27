// Prettier-grade Markdown formatter: aligned GFM tables, normalized fences,
// renumbered ordered lists, and `@moonknob`-backed `FormatStyle::resolve`.

///|
/// Formatting options for `Document::format`.
#derive(Eq)
pub(all) struct FormatStyle {
  /// Align GFM table pipes by visual column width.
  align_tables : Bool
  /// Renumber ordered list items sequentially starting from `start`.
  renumber_lists : Bool
  /// Preferred fence character (`'`'` or `'~'`).
  fence_char : Char
  /// Maximum prose wrap width (`0` disables wrapping).
  wrap_width : Int32
}

///|
/// Default Prettier-style Markdown formatting preset.
pub let default_format : FormatStyle = {
  align_tables: true,
  renumber_lists: true,
  fence_char: '`',
  wrap_width: 0,
}

///|
/// Resolve a `FormatStyle` with `@moonknob` three-layer precedence
/// (`Preset < Config < Flat`).
#callsite(autofill(loc))
pub fn FormatStyle::resolve(
  preset~ : FormatStyle = default_format,
  config? : FormatStyle,
  align_tables? : Bool,
  renumber_lists? : Bool,
  fence_char? : Char,
  wrap_width? : Int32,
  clash~ : @knob.OnClash[FormatStyle] = @knob.OnClash::Ignore,
  loc~ : SourceLoc,
) -> FormatStyle {
  let m = @knob.Merge::new(@knob.Wins::Extra)
  let base = match config {
    None => preset
    Some(c) =>
      {
        align_tables: m.pick(
          "align_tables",
          preset.align_tables,
          Some(c.align_tables),
        ),
        renumber_lists: m.pick(
          "renumber_lists",
          preset.renumber_lists,
          Some(c.renumber_lists),
        ),
        fence_char: m.pick("fence_char", preset.fence_char, Some(c.fence_char)),
        wrap_width: m.pick("wrap_width", preset.wrap_width, Some(c.wrap_width)),
      }
  }
  let merged : FormatStyle = {
    align_tables: m.pick("align_tables", base.align_tables, align_tables),
    renumber_lists: m.pick(
      "renumber_lists",
      base.renumber_lists,
      renumber_lists,
    ),
    fence_char: m.pick("fence_char", base.fence_char, fence_char),
    wrap_width: m.pick("wrap_width", base.wrap_width, wrap_width),
  }
  m.settle(clash, base, merged, "FormatStyle::resolve", loc~)
}

///|
/// Format `blocks` into normalized Markdown according to `style`.
pub fn format_markdown(
  blocks : Array[@ast.Block],
  style~ : FormatStyle = default_format,
) -> String {
  let ctx = MarkdownContext::new()
  let out = StringBuilder()
  format_blocks(out, blocks, ctx, style)
  out.to_string()
}

///|
fn format_blocks(
  out : StringBuilder,
  blocks : Array[@ast.Block],
  ctx : MarkdownContext,
  style : FormatStyle,
) -> Unit {
  for i, blk in blocks {
    if i > 0 {
      out.write_char('\n')
    }
    match blk {
      Table(table) if style.align_tables =>
        format_aligned_table(out, table, ctx)
      List(list) if style.renumber_lists => format_list(out, list, ctx, style)
      Code(code) if code.fenced => {
        let fence = repeat_char(style.fence_char, 3)
        out.write_string(fence)
        out.write_string(code.info)
        out.write_char('\n')
        out.write_string(code.text)
        if !code.text.is_empty() && !code.text.has_suffix("\n") {
          out.write_char('\n')
        }
        out.write_string(fence)
        out.write_char('\n')
      }
      Quote(children) => {
        let inner = StringBuilder()
        format_blocks(inner, children, ctx, style)
        for line in split_written_lines(inner.to_string()) {
          if line.is_empty() {
            out.write_string(">\n")
          } else {
            out.write_string("> ")
            out.write_string(line)
            out.write_char('\n')
          }
        }
      }
      Alert(alert) => {
        out.write_string("> [!")
        out.write_string(alert.kind.name().to_upper())
        out.write_char(']')
        if !alert.title.is_empty() {
          out.write_char(' ')
          out.write_string(alert.title)
        }
        out.write_char('\n')
        let inner = StringBuilder()
        format_blocks(inner, alert.blocks, ctx, style)
        for line in split_written_lines(inner.to_string()) {
          if line.is_empty() {
            out.write_string(">\n")
          } else {
            out.write_string("> ")
            out.write_string(line)
            out.write_char('\n')
          }
        }
      }
      _ => write_block(out, blk, ctx)
    }
  }
}

///|
fn format_list(
  out : StringBuilder,
  list : @ast.ListBlock,
  ctx : MarkdownContext,
  style : FormatStyle,
) -> Unit {
  for i, item in list.items {
    if i > 0 && !list.tight {
      out.write_char('\n')
    }
    let marker = match list.kind {
      Bullet(ch) => "\{ch} "
      Ordered(start, delim) => "\{start + i}\{delim} "
    }
    out.write_string(marker)
    match item.task {
      Unchecked => out.write_string("[ ] ")
      Checked => out.write_string("[x] ")
      Plain => ()
    }
    let inner = StringBuilder()
    format_blocks(inner, item.blocks, ctx, style)
    let lines = split_written_lines(inner.to_string())
    let pad = repeat_char(' ', marker.length())
    for li, line in lines {
      if li > 0 {
        if !line.is_empty() {
          out.write_string(pad)
        }
      }
      out.write_string(line)
      out.write_char('\n')
    }
  }
}

///|
fn visual_width(text : StringView) -> Int32 {
  let mut w = 0
  for c in text {
    let cp = c.to_int()
    if (cp >= 0x1100 && cp <= 0x115F) ||
      (cp >= 0x2E80 && cp <= 0xA4CF) ||
      (cp >= 0xAC00 && cp <= 0xD7A3) ||
      (cp >= 0xF900 && cp <= 0xFAFF) ||
      (cp >= 0xFE10 && cp <= 0xFE6F) ||
      (cp >= 0xFF00 && cp <= 0xFF60) ||
      (cp >= 0x20000 && cp <= 0x2FFFD) {
      w = w + 2
    } else {
      w = w + 1
    }
  }
  w
}

///|
fn format_aligned_table(
  out : StringBuilder,
  table : @ast.Table,
  ctx : MarkdownContext,
) -> Unit {
  let cols = table.head.length()
  if cols == 0 {
    return
  }
  let head_strs : Array[String] = []
  let widths : Array[Int32] = []
  for c = 0; c < cols; c = c + 1 {
    let s = cell_markdown(table.head[c], ctx)
    head_strs.push(s)
    let w = visual_width(s[:])
    widths.push(if w < 3 { 3 } else { w })
  }
  let body_strs : Array[Array[String]] = []
  for row in table.body {
    let r : Array[String] = []
    for c = 0; c < cols; c = c + 1 {
      let s = if c < row.length() { cell_markdown(row[c], ctx) } else { "" }
      r.push(s)
      let w = visual_width(s[:])
      if w > widths[c] {
        widths[c] = w
      }
    }
    body_strs.push(r)
  }
  // Header row
  write_aligned_row(out, head_strs, widths, table.align)
  // Delimiter row
  out.write_char('|')
  for c = 0; c < cols; c = c + 1 {
    let align : @ast.Align = if c < table.align.length() {
      table.align[c]
    } else {
      Default
    }
    let w = widths[c]
    out.write_char(' ')
    match align {
      Default => out.write_string(repeat_char('-', w))
      Left => {
        out.write_char(':')
        out.write_string(repeat_char('-', if w > 1 { w - 1 } else { 1 }))
      }
      Right => {
        out.write_string(repeat_char('-', if w > 1 { w - 1 } else { 1 }))
        out.write_char(':')
      }
      Center => {
        out.write_char(':')
        out.write_string(repeat_char('-', if w > 2 { w - 2 } else { 1 }))
        out.write_char(':')
      }
    }
    out.write_string(" |")
  }
  out.write_char('\n')
  // Body rows
  for row in body_strs {
    write_aligned_row(out, row, widths, table.align)
  }
}

///|
fn write_aligned_row(
  out : StringBuilder,
  cells : Array[String],
  widths : Array[Int32],
  aligns : Array[@ast.Align],
) -> Unit {
  out.write_char('|')
  for c, cell in cells {
    let pad = widths[c] - visual_width(cell[:])
    let align : @ast.Align = if c < aligns.length() {
      aligns[c]
    } else {
      Default
    }
    out.write_char(' ')
    match align {
      Right => {
        out.write_string(repeat_char(' ', pad))
        out.write_string(cell)
      }
      Center => {
        let left = pad / 2
        out.write_string(repeat_char(' ', left))
        out.write_string(cell)
        out.write_string(repeat_char(' ', pad - left))
      }
      Default | Left => {
        out.write_string(cell)
        out.write_string(repeat_char(' ', pad))
      }
    }
    out.write_string(" |")
  }
  out.write_char('\n')
}

///|
fn cell_markdown(inlines : Array[@ast.Inline], ctx : MarkdownContext) -> String {
  let sb = StringBuilder()
  write_inlines(sb, inlines, ctx, false)
  sb.to_string().replace_all(old="|", new="\\|")
}

///|
fn repeat_char(ch : Char, count : Int32) -> String {
  let sb = StringBuilder()
  for _ in 0..<count {
    sb.write_char(ch)
  }
  sb.to_string()
}
