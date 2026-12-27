// GitHub Alerts (`> [!NOTE]` .. `> [!CAUTION]`) post-processing pass.

///|
/// Match a case-insensitive `[!KIND]` marker at the start of `text`, returning
/// `(kind, optional_custom_title, rest_offset)` when recognized.
pub fn parse_alert_marker(
  text : StringView,
) -> (@ast.AlertKind, String, Int32)? {
  let n = text.length()
  if n < 6 || text.at(0) != '[' || text.at(1) != '!' {
    return None
  }
  let mut close = 2
  while close < n && text.at(close) != ']' && text.at(close) != '\n' {
    close = close + 1
  }
  if close >= n || text.at(close) != ']' {
    return None
  }
  let raw_kind = text.clamped_view(start=2, end=close).to_lower().to_owned()
  let kind : @ast.AlertKind = match raw_kind {
    "note" => Note
    "tip" => Tip
    "important" => Important
    "warning" => Warning
    "caution" => Caution
    _ => return None
  }
  let mut rest = close + 1
  if rest < n && (text.at(rest) == ' ' || text.at(rest) == '\t') {
    while rest < n && (text.at(rest) == ' ' || text.at(rest) == '\t') {
      rest = rest + 1
    }
    let mut eol = rest
    while eol < n && text.at(eol) != '\n' {
      eol = eol + 1
    }
    let title = @text.trim_view(text.clamped_view(start=rest, end=eol)).to_owned()
    let next = if eol < n && text.at(eol) == '\n' { eol + 1 } else { eol }
    return Some((kind, title, next))
  }
  if rest == n {
    return Some((kind, "", rest))
  }
  if text.at(rest) == '\n' {
    return Some((kind, "", rest + 1))
  }
  None
}

///|
/// Promote `Block::Quote` nodes whose first paragraph starts with a GitHub
/// alert marker (`[!NOTE]`, `[!TIP]`, `[!IMPORTANT]`, `[!WARNING]`,
/// `[!CAUTION]`) into first-class `Block::Alert` nodes.
pub fn promote_alerts(
  blocks : Array[@ast.Block],
  flavor : @ast.Flavor,
) -> Array[@ast.Block] {
  if !flavor.alerts {
    return blocks
  }
  let out : Array[@ast.Block] = []
  for blk in blocks {
    out.push(promote_alert_block(blk, flavor))
  }
  out
}

///|
fn promote_alert_block(blk : @ast.Block, flavor : @ast.Flavor) -> @ast.Block {
  match blk {
    Quote(children) => {
      let promoted_children = promote_alerts(children, flavor)
      match try_alert_from_quote(promoted_children) {
        Some(alert) => Alert(alert)
        None => Quote(promoted_children)
      }
    }
    List(list) => {
      let items : Array[@ast.Item] = []
      for item in list.items {
        items.push({
          blocks: promote_alerts(item.blocks, flavor),
          task: item.task,
        })
      }
      List({ kind: list.kind, tight: list.tight, items, })
    }
    Footnote(f) =>
      Footnote({
        label: f.label,
        blocks: promote_alerts(f.blocks, flavor),
        number: f.number,
        backrefs: f.backrefs,
      })
    Directive(d) =>
      Directive({
        name: d.name,
        attrs: d.attrs,
        body: d.body,
        blocks: promote_alerts(d.blocks, flavor),
      })
    Alert(a) =>
      Alert({
        kind: a.kind,
        title: a.title,
        blocks: promote_alerts(a.blocks, flavor),
      })
    _ => blk
  }
}

///|
fn try_alert_from_quote(children : Array[@ast.Block]) -> @ast.Alert? {
  if children.is_empty() {
    return None
  }
  let first = children[0]
  let inlines = match first {
    Paragraph(xs) => xs
    _ => return None
  }
  if inlines.is_empty() {
    return None
  }
  let lead = match inlines[0] {
    Text(s) => s
    _ => return None
  }
  let (kind, custom_title, consumed) = match parse_alert_marker(lead[:]) {
    Some(hit) => hit
    None => return None
  }
  let rest_inlines : Array[@ast.Inline] = []
  let mut title = custom_title
  if consumed < lead.length() {
    rest_inlines.push(
      Text(lead.clamped_view(start=consumed, end=lead.length()).to_owned()),
    )
    for i = 1; i < inlines.length(); i = i + 1 {
      rest_inlines.push(inlines[i])
    }
  } else if inlines.length() > 1 {
    match inlines[1] {
      Break(_) =>
        for i = 2; i < inlines.length(); i = i + 1 {
          rest_inlines.push(inlines[i])
        }
      _ =>
        for i = 1; i < inlines.length(); i = i + 1 {
          rest_inlines.push(inlines[i])
        }
    }
  }
  // If custom_title was empty and the alert marker ended on its own line, keep
  // empty title so renderers fall back to `kind.default_title()`.
  let body : Array[@ast.Block] = []
  if !rest_inlines.is_empty() {
    body.push(Paragraph(rest_inlines))
  }
  for i = 1; i < children.length(); i = i + 1 {
    body.push(children[i])
  }
  // Trim trailing newline artifacts from custom title if any.
  title = @text.trim_view(title[:]).to_owned()
  Some({ kind, title, blocks: body, })
}
