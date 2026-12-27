// Building the public AST from the scratch block tree, plus top-level
// support for block math (`$$...$$`, ```` ```math ````), directives
// (`:::name{attrs}...:::`), and custom `BlockRule` extensions.

///|
/// The blocks inside `parent`, in order.
pub fn build_blocks(
  tree : Tree,
  refs : Map[String, @inline.Reference],
  flavor : @ast.Flavor,
  parent : Int32,
  stop_at : Int32,
  rules? : @rule.RuleSet,
) -> Array[@ast.Block] {
  let out : Array[@ast.Block] = []
  let mut node = tree.nodes[parent].first_child
  while node >= 0 && node != stop_at {
    match tree.nodes[node].kind {
      Paragraph => {
        let text = tree.nodes[node].content.to_string()
        out.push(Paragraph(@inline.parse_inlines(text, refs, flavor, rules?)))
      }
      Heading => {
        let text = tree.nodes[node].content.to_string()
        out.push(
          Heading({
            level: tree.nodes[node].level,
            content: @inline.parse_inlines(text, refs, flavor, rules?),
          }),
        )
      }
      Code => {
        let text = tree.nodes[node].content.to_string()
        let info = tree.nodes[node].info
        let fenced = tree.nodes[node].fenced
        if flavor.math && fenced && @ext.is_math_fence(info[:]) {
          out.push(Math(text))
        } else {
          out.push(Code({ info, text, fenced, }))
        }
      }
      Html => out.push(Html(tree.nodes[node].content.to_string()))
      ThematicBreak => out.push(Break)
      Quote =>
        out.push(Quote(build_blocks(tree, refs, flavor, node, -1, rules?)))
      List => out.push(List(build_list(tree, refs, flavor, node, rules?)))
      Table => out.push(Table(build_table(tree, refs, flavor, node, rules?)))
      FootnoteDefinition => {
        let label = tree.nodes[node].info
        out.push(
          Footnote({
            label,
            blocks: build_blocks(tree, refs, flavor, node, -1, rules?),
            number: 0,
            backrefs: 0,
          }),
        )
      }
      _ => ()
    }
    node = tree.nodes[node].next
  }
  out
}

///|
fn build_list(
  tree : Tree,
  refs : Map[String, @inline.Reference],
  flavor : @ast.Flavor,
  index : Int32,
  rules? : @rule.RuleSet,
) -> @ast.ListBlock {
  let node = tree.nodes[index]
  let kind : @ast.ListKind = match node.shape {
    Bullet(marker) => @ast.ListKind::Bullet(marker)
    Ordered(start, delimiter) => @ast.ListKind::Ordered(start, delimiter)
    NoList => @ast.ListKind::Bullet('-')
  }
  let items : Array[@ast.Item] = []
  let mut item = node.first_child
  while item >= 0 {
    items.push({
      blocks: build_blocks(tree, refs, flavor, item, -1, rules?),
      task: tree.nodes[item].task,
    })
    item = tree.nodes[item].next
  }
  { kind, tight: node.tight, items, }
}

///|
fn build_table(
  tree : Tree,
  refs : Map[String, @inline.Reference],
  flavor : @ast.Flavor,
  index : Int32,
  rules? : @rule.RuleSet,
) -> @ast.Table {
  let node = tree.nodes[index]
  let head : Array[Array[@ast.Inline]] = []
  let body : Array[Array[Array[@ast.Inline]]] = []
  let mut row = node.first_child
  while row >= 0 {
    let cells : Array[Array[@ast.Inline]] = []
    let mut cell = tree.nodes[row].first_child
    while cell >= 0 {
      cells.push(
        @inline.parse_inlines(
          tree.nodes[cell].content.to_string(),
          refs,
          flavor,
          rules?,
        ),
      )
      cell = tree.nodes[cell].next
    }
    if tree.nodes[row].header {
      for cell_inlines in cells {
        head.push(cell_inlines)
      }
    } else {
      body.push(cells)
    }
    row = tree.nodes[row].next
  }
  { align: node.align, head, body, }
}

///|
/// Full line-oriented parse returning `(blocks, top_level_lines, refs)`.
/// Handles `$$...$$` block math, `:::name{attrs}...:::` directives, custom
/// `BlockRule`s, and GitHub Alert promotion when enabled by `flavor`.
pub fn parse_lines(
  lines : Array[String],
  flavor : @ast.Flavor,
  refs : Map[String, @inline.Reference],
  rules? : @rule.RuleSet,
) -> (Array[@ast.Block], Array[@ast.LineSpan]) {
  let has_block_rules = match rules {
    Some(r) => !r.block_rules.is_empty()
    None => false
  }
  let has_ext = flavor.math || flavor.directives || has_block_rules
  if !has_ext {
    let parser = BlockParser::new(flavor, refs, rules?)
    for line in lines {
      parser.process_line(line)
    }
    parser.close_all()
    let spans = top_level_lines(parser.tree)
    let blocks = build_blocks(
      parser.tree,
      parser.refs,
      flavor,
      parser.root,
      -1,
      rules?,
    )
    return (@ext.promote_alerts(blocks, flavor), spans)
  }
  let blocks : Array[@ast.Block] = []
  let spans : Array[@ast.LineSpan] = []
  let pending : Array[String] = []
  let mut pending_start = 1
  let flush = fn(end_line : Int32) {
    if pending.is_empty() {
      return
    }
    let parser = BlockParser::new(flavor, refs, rules?)
    for pl in pending {
      parser.process_line(pl)
    }
    parser.close_all()
    let seg_spans = top_level_lines(parser.tree)
    let seg_blocks = build_blocks(
      parser.tree,
      parser.refs,
      flavor,
      parser.root,
      -1,
      rules?,
    )
    let promoted = @ext.promote_alerts(seg_blocks, flavor)
    for b in promoted {
      blocks.push(b)
    }
    for sp in seg_spans {
      let off = pending_start - 1
      spans.push({ first: sp.first + off, last: sp.last + off, })
    }
    let _ = end_line
    pending.clear()
  }
  let n = lines.length()
  let mut i = 0
  let mut in_fence_ch = 0
  let mut in_fence_len = 0
  while i < n {
    let line = lines[i]
    let line_no = i + 1
    // Track code fences so `$$` / `:::` inside fenced code stay untouched.
    let mut lead = 0
    while lead < line.length() && @text.cu(line[:], lead) == 0x20 && lead < 4 {
      lead = lead + 1
    }
    if in_fence_ch != 0 {
      pending.push(line)
      if lead < 4 &&
        scan_close_code_fence(line[:], lead) >= in_fence_len &&
        @text.cu(line[:], lead) == in_fence_ch {
        in_fence_ch = 0
        in_fence_len = 0
      }
      i = i + 1
      continue
    }
    if lead < 4 {
      let flen = scan_open_code_fence(line[:], lead)
      if flen >= 3 {
        in_fence_ch = @text.cu(line[:], lead)
        in_fence_len = flen
        if pending.is_empty() {
          pending_start = line_no
        }
        pending.push(line)
        i = i + 1
        continue
      }
    }
    // Custom BlockRule check.
    match rules {
      Some(r) if !r.block_rules.is_empty() =>
        match r.try_block(lines[:], i, flavor) {
          Some((blk, consumed)) if consumed > 0 => {
            flush(line_no - 1)
            blocks.push(blk)
            spans.push({ first: line_no, last: line_no + consumed - 1, })
            i = i + consumed
            continue
          }
          _ => ()
        }
      _ => ()
    }
    // Standalone `$$` block math.
    if flavor.math && lead < 4 && @ext.is_math_fence_line(line[:]) {
      let mut j = i + 1
      let body = StringBuilder()
      while j < n && !@ext.is_math_fence_line(lines[j][:]) {
        body.write_string(lines[j])
        j = j + 1
      }
      if j < n {
        flush(line_no - 1)
        blocks.push(Math(body.to_string()))
        spans.push({ first: line_no, last: j + 1, })
        i = j + 1
        continue
      }
    }
    // Container directive `:::name{attrs} ... :::`.
    if flavor.directives && lead < 4 {
      match
        @ext.parse_directive_open(
          line.clamped_view(start=lead, end=line.length()),
        ) {
        Some((open_len, name, attrs)) => {
          let mut j = i + 1
          let inner_lines : Array[String] = []
          let body = StringBuilder()
          while j < n && !@ext.is_directive_close(lines[j][:], open_len) {
            inner_lines.push(lines[j])
            body.write_string(lines[j])
            j = j + 1
          }
          if j < n {
            flush(line_no - 1)
            let (inner_blocks, _) = parse_lines(
              inner_lines,
              flavor,
              refs,
              rules?,
            )
            blocks.push(
              Directive({
                name,
                attrs,
                body: body.to_string(),
                blocks: inner_blocks,
              }),
            )
            spans.push({ first: line_no, last: j + 1, })
            i = j + 1
            continue
          }
        }
        None => ()
      }
    }
    if pending.is_empty() {
      pending_start = line_no
    }
    pending.push(line)
    i = i + 1
  }
  flush(n)
  (blocks, spans)
}
