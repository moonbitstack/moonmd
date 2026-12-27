///|
/// A run of tildes, which may open or close a strikethrough. Only runs of one
/// or two count.
fn Subject::handle_strike(self : Subject) -> Unit {
  let before = if self.pos == 0 {
    '\n'
  } else {
    flanking_before(self.input[:], self.pos, false)
  }
  let start = self.pos
  let mut count = 0
  while self.peek(self.pos) == 0x7E && count < 100 {
    count = count + 1
    self.pos = self.pos + 1
  }
  let after = if self.eof() {
    '\n'
  } else {
    flanking_after(self.input[:], self.pos, false)
  }
  let space_before = @text.is_unicode_space(before)
  let space_after = @text.is_unicode_space(after)
  let punct_before = @text.is_unicode_punct(before)
  let punct_after = @text.is_unicode_punct(after)
  let left = count > 0 &&
    !space_after &&
    !(punct_after && !space_before && !punct_before)
  let right = count > 0 &&
    !space_before &&
    !(punct_before && !space_after && !punct_after)
  let text = self.input.clamped_view(start~, end=self.pos)
  let node = self.add_text(text)
  if (left || right) && (count == 1 || count == 2) {
    self.push_delimiter(0x7E, left, right, node)
  }
}

///|
/// A link, an image, or a `]` that closes nothing.
fn Subject::handle_close_bracket(self : Subject) -> Unit {
  self.pos = self.pos + 1
  let initial_pos = self.pos
  let opener = self.last_bracket
  if opener < 0 {
    let _ = self.add_text("]")
    return
  }
  let is_image = self.brackets[opener].image
  if !is_image && self.no_link_openers {
    self.pop_bracket()
    let _ = self.add_text("]")
    return
  }
  let after_link_text = self.pos
  let mut matched = false
  let mut url = ""
  let mut title = ""
  let text = self.input[:]
  if self.peek(self.pos) == 0x28 {
    let spaces = @text.scan_spacechars(text, self.pos + 1)
    let (raw_url, url_len) = scan_link_url(text, self.pos + 1 + spaces)
    if url_len >= 0 {
      let end_url = self.pos + 1 + spaces + url_len
      let start_title = end_url + @text.scan_spacechars(text, end_url)
      let end_title = if start_title == end_url {
        start_title
      } else {
        start_title + @text.scan_link_title(text, start_title)
      }
      let end_all = end_title + @text.scan_spacechars(text, end_title)
      if self.peek(end_all) == 0x29 {
        self.pos = end_all + 1
        url = @text.clean_url(raw_url[:])
        title = @text.clean_title(
          text.clamped_view(start=start_title, end=end_title),
        )
        matched = true
      } else {
        self.pos = after_link_text
      }
    } else {
      self.pos = after_link_text
    }
  }
  if !matched {
    let mut found_label = false
    let mut raw_label = ""
    let (label, label_len) = scan_link_label(text, self.pos)
    if label_len > 0 {
      raw_label = label
      found_label = true
      self.pos = self.pos + label_len
    }
    if !found_label {
      self.pos = initial_pos
    }
    if (!found_label || raw_label.is_empty()) &&
      !self.brackets[opener].bracket_after {
      raw_label = self.input
        .clamped_view(start=self.brackets[opener].pos, end=initial_pos - 1)
        .to_owned()
      found_label = true
    }
    if found_label {
      match self.refs.get(@text.normalize_label(raw_label[:])) {
        Some(reference) => {
          url = reference.url
          title = reference.title
          matched = true
        }
        None => ()
      }
    }
  }
  if !matched &&
    self.flavor.footnotes &&
    !is_image &&
    self.peek(self.brackets[opener].body_start) == 0x5E &&
    self.tree.takes_within_limit(self.brackets[opener].inl) {
    // `[^label]` is a footnote reference: it points at a definition by its
    // label, which is resolved to a number when the document is rendered. The
    // label is taken from the source between the caret and the close.
    self.pos = initial_pos
    let body_start = self.brackets[opener].body_start
    let label = self.input
      .clamped_view(start=body_start + 1, end=initial_pos - 1)
      .to_owned()
    if label.length() > 0 {
      let opener_inl = self.brackets[opener].inl
      let fnref = self.tree.make(FootnoteRefNode, label, label.length(), "")
      self.tree.insert_after(opener_inl, fnref)
      let mut node = self.tree.nodes[fnref].next
      while node >= 0 {
        let next = self.tree.nodes[node].next
        self.tree.detach(node)
        self.tree.append_child(fnref, node)
        node = next
      }
      self.tree.detach(opener_inl)
      self.process_emphasis(self.brackets[opener].pos)
      self.pop_bracket()
      return
    }
  }
  if !matched || !self.tree.takes_within_limit(self.brackets[opener].inl) {
    self.pop_bracket()
    self.pos = initial_pos
    let _ = self.add_text("]")
    return
  }
  let opener_inl = self.brackets[opener].inl
  let link = self.tree.make(
    if is_image {
      ImageNode
    } else {
      LinkNode
    },
    url,
    url.length(),
    title,
  )
  self.tree.insert_after(opener_inl, link)
  let mut node = self.tree.nodes[link].next
  while node >= 0 {
    let next = self.tree.nodes[node].next
    self.tree.detach(node)
    self.tree.append_child(link, node)
    node = next
  }
  self.tree.detach(opener_inl)
  self.process_emphasis(self.brackets[opener].pos)
  self.pop_bracket()
  if !is_image {
    self.no_link_openers = true
  }
}
