///|
fn consolidate_text(tree : InlineTree, parent : Int32) -> Unit {
  let mut node = tree.nodes[parent].first_child
  while node >= 0 {
    let next = tree.nodes[node].next
    if tree.nodes[node].kind == TextNode {
      if tree.nodes[node].text_len == 0 {
        tree.detach(node)
      } else {
        let mut sibling = tree.nodes[node].next
        while sibling >= 0 && tree.nodes[sibling].kind == TextNode {
          let following = tree.nodes[sibling].next
          let merged = tree.literal(node).to_owned() +
            tree.literal(sibling).to_owned()
          tree.nodes[node].text = merged
          tree.nodes[node].text_len = merged.length()
          tree.detach(sibling)
          sibling = following
        }
      }
    } else {
      consolidate_text(tree, node)
    }
    node = next
  }
}

///|
/// Where an address starts: alphanumerics and the few punctuation marks an
/// address may hold, or the `mailto:` and `xmpp:` protocols in front of them.
fn email_local_char(c : Int32) -> Bool {
  @text.is_alnum(c) || c == 0x2E || c == 0x2B || c == 0x2D || c == 0x5F
}

///|
/// Find the addresses in a text node and turn them into links.
fn Subject::postprocess_emails(self : Subject, parent : Int32) -> Unit {
  let mut node = self.tree.nodes[parent].first_child
  while node >= 0 {
    let next = self.tree.nodes[node].next
    let kind = self.tree.nodes[node].kind
    if kind == LinkNode {
      ()
    } else if kind == TextNode {
      self.split_emails(node)
    } else if kind == ImageNode ||
      kind == CodeNode ||
      kind == HtmlNode ||
      kind == SoftBreakNode ||
      kind == HardBreakNode {
      ()
    } else {
      self.postprocess_emails(node)
    }
    node = next
  }
}

///|
/// One address found in a text node.
priv struct EmailMatch {
  start : Int32
  end : Int32
  auto_mailto : Bool
}

///|
/// Scan the text for addresses and replace them with links, keeping the text
/// around them.
fn Subject::split_emails(self : Subject, node : Int32) -> Unit {
  let text = self.tree.literal(node).to_owned()
  let n = text.length()
  let matches : Array[EmailMatch] = []
  let mut offset = 0
  while offset < n {
    // The next `@`.
    let mut at = offset
    while at < n && @text.cu(text[:], at) != 0x40 {
      at = at + 1
    }
    if at >= n {
      break
    }
    // The local part, and any protocol in front of it.
    let mut start = at
    while start > 0 && email_local_char(@text.cu(text[:], start - 1)) {
      start = start - 1
    }
    let mut auto_mailto = true
    let mut is_xmpp = false
    let rest = text.clamped_view(start=0, end=start)
    if rest.has_suffix("mailto:"[:]) && protocol_boundary(rest, 7) {
      auto_mailto = false
      start = start - 7
    } else if rest.has_suffix("xmpp:"[:]) && protocol_boundary(rest, 5) {
      auto_mailto = false
      is_xmpp = true
      start = start - 5
    }
    if start == at {
      offset = at + 1
      continue
    }
    // The domain.
    let mut link_end = 1
    let mut segments = 0
    let mut retry = false
    while at + link_end < n {
      let c = @text.cu(text[:], at + link_end)
      if @text.is_alnum(c) {
        link_end = link_end + 1
      } else if c == 0x40 {
        offset = at + 1
        at = at + 1
        retry = true
        break
      } else if c == 0x2E &&
        at + link_end + 1 < n &&
        @text.is_alnum(@text.cu(text[:], at + link_end + 1)) {
        segments = segments + 1
        link_end = link_end + 1
      } else if c == 0x2F && is_xmpp {
        link_end = link_end + 1
      } else if c == 0x2D || c == 0x5F {
        link_end = link_end + 1
      } else {
        break
      }
    }
    if retry {
      continue
    }
    let last = @text.cu(text[:], at + link_end - 1)
    if link_end < 2 || segments == 0 || !(@text.is_alpha(last) || last == 0x2E) {
      offset = at + link_end
      continue
    }
    let end = autolink_delim(text[:], at, link_end)
    if end == 0 {
      offset = at + 1
      continue
    }
    matches.push({ start, end: at + end, auto_mailto, })
    offset = at + end
  }
  if matches.length() == 0 {
    return
  }
  let parent = self.tree.nodes[node].parent
  let _ = parent
  let mut cursor = 0
  let mut anchor = node
  for match_ in matches {
    if match_.start > cursor {
      let piece_text = text
        .clamped_view(start=cursor, end=match_.start)
        .to_owned()
      let piece = self.tree.make(TextNode, piece_text, piece_text.length(), "")
      self.tree.insert_after(anchor, piece)
      anchor = piece
    }
    let written = text
      .clamped_view(start=match_.start, end=match_.end)
      .to_owned()
    let destination = if match_.auto_mailto {
      "mailto:" + written
    } else {
      written
    }
    let link = self.tree.make(LinkNode, destination, destination.length(), "")
    self.tree.insert_after(anchor, link)
    let label = self.tree.make(TextNode, written, written.length(), "")
    self.tree.append_child(link, label)
    anchor = link
    cursor = match_.end
  }
  if cursor < n {
    let piece = self.tree.make(
      TextNode,
      text.clamped_view(start=cursor, end=n).to_owned(),
      n - cursor,
      "",
    )
    self.tree.insert_after(anchor, piece)
  }
  self.tree.detach(node)
}

///|
/// Whether a protocol is a word of its own, not the tail of a longer one.
fn protocol_boundary(text : StringView, length : Int32) -> Bool {
  let before = text.length() - length
  before == 0 || !@text.is_alnum(@text.cu(text, before - 1))
}
