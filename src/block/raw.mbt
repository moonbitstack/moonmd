///|
fn accepts_lines(kind : Kind) -> Bool {
  kind == Paragraph || kind == Heading || kind == Code
}

///|
/// Add a child block, closing parents that cannot hold it. Returns the child.
fn BlockParser::add_child(
  self : BlockParser,
  parent : Int32,
  kind : Kind,
) -> Int32 {
  let mut parent = parent
  while !self.tree.can_contain(parent, kind) {
    parent = self.finalize(parent)
  }
  let child = self.tree.make(kind, self.line_number - 1)
  self.tree.append_child(parent, child)
  child
}

///|
/// Strip the link reference definitions a paragraph starts with. Returns false
/// when nothing is left, in which case the paragraph is not a paragraph at all.
fn BlockParser::resolve_reference_link_definitions(
  self : BlockParser,
  index : Int32,
) -> Bool {
  let content = self.tree.nodes[index].content
  let text = content.to_string()
  let mut pos = 0
  while pos < text.length() && @text.cu(text[:], pos) == 0x5B {
    match @inline.parse_reference(text[:], pos, self.refs) {
      Some(next) => pos = next
      None => break
    }
  }
  let rest = text.clamped_view(start=pos, end=text.length())
  let keep = rest.to_owned()
  content.reset()
  content.write_string(keep)
  !@text.is_blank(rest)
}

///|
/// Close a block: whatever the block phase still has to do with it happens
/// here. Returns the parent, which becomes the new innermost open block.
fn BlockParser::finalize(self : BlockParser, index : Int32) -> Int32 {
  let parent = self.tree.nodes[index].parent
  self.tree.nodes[index].open = false
  match self.tree.nodes[index].kind {
    Paragraph =>
      if !self.resolve_reference_link_definitions(index) {
        self.tree.unlink(index)
      }
    Code => {
      let node = self.tree.nodes[index]
      if !node.fenced {
        remove_trailing_blank_lines(node.content)
        node.content.write_char('\n')
      } else {
        let text = node.content.to_string()
        let mut eol = 0
        while eol < text.length() &&
              !(@text.cu(text[:], eol) == 0x0A || @text.cu(text[:], eol) == 0x0D) {
          eol = eol + 1
        }
        let info = text.clamped_view(start=0, end=eol)
        node.info = @text.unescape_backslashes(
          @text.trim_view(@text.html_unescape(info)),
        )
        let mut start = eol
        if @text.cu(text[:], start) == 0x0D {
          start = start + 1
        }
        if @text.cu(text[:], start) == 0x0A {
          start = start + 1
        }
        let rest = text.clamped_view(start~, end=text.length()).to_owned()
        node.content.reset()
        node.content.write_string(rest)
      }
    }
    List => {
      let mut tight = true
      let mut item = self.tree.nodes[index].first_child
      while item >= 0 && tight {
        let item_node = self.tree.nodes[item]
        if item_node.blank && item_node.next >= 0 {
          tight = false
          break
        }
        let mut sub = item_node.first_child
        while sub >= 0 {
          let sub_node = self.tree.nodes[sub]
          if (item_node.next >= 0 || sub_node.next >= 0) &&
            self.tree.ends_with_blank_line(sub) {
            tight = false
            break
          }
          sub = sub_node.next
        }
        item = item_node.next
      }
      self.tree.nodes[index].tight = tight
    }
    _ => ()
  }
  parent
}

///|
/// Drop the blank lines a block ended with, then cut at the first line ending
/// after the last line that had something on it.
fn remove_trailing_blank_lines(content : StringBuilder) -> Unit {
  let text = content.to_string()
  let n = text.length()
  let mut i = n - 1
  while i >= 0 {
    let c = @text.cu(text[:], i)
    if c != 0x20 && c != 0x09 && c != 0x0A && c != 0x0D {
      break
    }
    i = i - 1
  }
  if i < 0 {
    content.reset()
    return
  }
  let mut end = i
  while end < n &&
        !(@text.cu(text[:], end) == 0x0A || @text.cu(text[:], end) == 0x0D) {
    end = end + 1
  }
  let keep = text.clamped_view(start=0, end~).to_owned()
  content.reset()
  content.write_string(keep)
}

///|
/// Add the rest of the line to the innermost container, closing the blocks the
/// line did not match.
fn BlockParser::add_text_to_container(
  self : BlockParser,
  container : Int32,
  last_matched : Int32,
) -> Unit {
  let mut container = container
  self.find_first_nonspace()
  let container_kind = self.tree.nodes[container].kind
  if self.tree.nodes[container].last_child >= 0 && self.blank {
    let last = self.tree.nodes[container].last_child
    self.tree.nodes[last].blank = true
  }
  let last_line_blank = self.blank &&
    container_kind != Quote &&
    container_kind != Heading &&
    container_kind != ThematicBreak &&
    !(container_kind == Code && self.tree.nodes[container].fenced) &&
    !(container_kind == Item &&
    self.tree.nodes[container].first_child < 0 &&
    self.tree.nodes[container].start_line == self.line_number - 1)
  self.tree.nodes[container].blank = last_line_blank
  let mut ancestor = self.tree.nodes[container].parent
  while ancestor >= 0 {
    self.tree.nodes[ancestor].blank = false
    ancestor = self.tree.nodes[ancestor].parent
  }
  if self.current != last_matched &&
    container == last_matched &&
    !self.blank &&
    self.tree.nodes[self.current].kind == Paragraph {
    self.add_line(self.current)
    return
  }
  while self.current != last_matched {
    self.current = self.finalize(self.current)
  }
  if container_kind == Code {
    self.add_line(container)
  } else if container_kind == Html {
    self.add_line(container)
    let html_type = self.tree.nodes[container].html_type
    if @text.scan_html_block_end(self.line[:], self.first_nonspace, html_type) {
      self.tree.nodes[container].last_line = self.line_number - 1
      container = self.finalize(container)
    }
  } else if self.blank {
    ()
  } else if accepts_lines(container_kind) {
    if container_kind == Heading && !self.tree.nodes[container].setext {
      self.chop_trailing_hashtags()
    }
    self.advance_offset(self.first_nonspace - self.offset, false)
    self.add_line(container)
  } else if container_kind == Table ||
    container_kind == TableRow ||
    container_kind == TableCell {
    ()
  } else {
    container = self.add_child(container, Paragraph)
    self.advance_offset(self.first_nonspace - self.offset, false)
    self.add_line(container)
  }
  self.current = container
}

///|
/// Remove the closing `#` sequence of an ATX heading from its content.
fn BlockParser::chop_trailing_hashtags(self : BlockParser) -> Unit {
  let text = self.line[:]
  let mut end = self.line_end
  while end > 0 && @text.is_blank_char(@text.cu(text, end - 1)) {
    end = end - 1
  }
  let original = end - 1
  let mut n = original
  while n >= 0 && @text.cu(text, n) == 0x23 {
    n = n - 1
  }
  if n != original && n >= 0 && @text.is_space_or_tab(@text.cu(text, n)) {
    while n > 0 && @text.is_blank_char(@text.cu(text, n - 1)) {
      n = n - 1
    }
    self.line_end = n
  } else {
    self.line_end = end
  }
}

///|
/// Process one line, which always ends with a newline.
pub fn BlockParser::process_line(self : BlockParser, line : String) -> Unit {
  self.line = line
  self.line_end = line.length()
  self.offset = 0
  self.column = 0
  self.first_nonspace = 0
  self.first_nonspace_column = 0
  self.indent = 0
  self.blank = false
  self.partial_tab = false
  self.line_number = self.line_number + 1
  let (last_matched, all_matched) = self.check_open_blocks()
  if last_matched < 0 {
    return
  }
  let container = self.open_new_blocks(last_matched, all_matched)
  self.add_text_to_container(container, last_matched)
  self.mark_line_end()
}

///|
/// Note on every block this line belongs to that the line reached it. A blank
/// line inside a code block or a raw HTML block is part of it; anywhere else a
/// blank line only ends the block, so the last line with something on it is
/// where the block stopped.
fn BlockParser::mark_line_end(self : BlockParser) -> Unit {
  let kind = self.tree.nodes[self.current].kind
  if @text.is_blank(self.line[:]) && kind != Code && kind != Html {
    return
  }
  let mut node = self.current
  while node >= 0 {
    self.tree.nodes[node].last_line = self.line_number - 1
    node = self.tree.nodes[node].parent
  }
}

///|
/// Close everything still open. The document is the last to go.
pub fn BlockParser::close_all(self : BlockParser) -> Unit {
  while self.current != self.root {
    self.current = self.finalize(self.current)
  }
  let _ = self.finalize(self.root)
}
