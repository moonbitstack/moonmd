///|
fn BlockParser::open_new_blocks(
  self : BlockParser,
  container : Int32,
  all_matched : Bool,
) -> Int32 {
  let mut container = container
  let mut maybe_lazy = self.tree.nodes[self.current].kind == Paragraph
  let mut cont_type = self.tree.nodes[container].kind
  while cont_type != Code && cont_type != Html {
    let depth = self.tree.depth(container)
    self.find_first_nonspace()
    let indented = self.indent >= CODE_INDENT
    let first = self.first_nonspace
    let text = self.line[:]
    let atx = if indented { 0 } else { scan_atx_heading_start(text, first) }
    let fence = if indented { 0 } else { scan_open_code_fence(text, first) }
    let html_start = if indented {
      0
    } else {
      @text.scan_html_block_start(text, first)
    }
    let html_start_seven = if indented ||
      html_start != 0 ||
      cont_type == Paragraph {
      0
    } else if @text.scan_html_block_start_7(text, first) {
      7
    } else {
      0
    }
    let setext = if !indented && cont_type == Paragraph {
      scan_setext_heading_line(text, first)
    } else {
      0
    }
    let thematic = if !indented && !(cont_type == Paragraph && !all_matched) {
      scan_thematic_break(text, first)
    } else {
      0
    }
    let max_depth = self.depth_limit()
    let foot = if !indented && self.flavor.footnotes && depth < max_depth {
      scan_footnote_definition(text, first)
    } else {
      0
    }
    let marker = if (!indented || cont_type == List) &&
      self.indent < CODE_INDENT &&
      depth < max_depth {
      parse_list_marker(text, first, cont_type == Paragraph)
    } else {
      None
    }
    let marker_matched = marker is Some(_)
    let opened_html = if html_start != 0 {
      html_start
    } else {
      html_start_seven
    }
    if !indented && self.peek(first) == 0x3E && depth < max_depth {
      let start = first
      self.advance_offset(start + 1 - self.offset, false)
      if @text.is_space_or_tab(self.peek(self.offset)) {
        self.advance_offset(1, true)
      }
      container = self.add_child(container, Quote)
    } else if atx != 0 {
      let heading_start = first
      self.advance_offset(heading_start + atx - self.offset, false)
      container = self.add_child(container, Heading)
      let mut hashpos = first
      let mut level = 0
      while self.peek(hashpos) == 0x23 {
        level = level + 1
        hashpos = hashpos + 1
      }
      self.tree.nodes[container].level = level
      self.tree.nodes[container].setext = false
    } else if fence != 0 {
      container = self.add_child(container, Code)
      self.tree.nodes[container].fenced = true
      self.tree.nodes[container].fence_char = self.peek(first)
      self.tree.nodes[container].fence_length = fence
      self.tree.nodes[container].fence_offset = first - self.offset
      self.tree.nodes[container].info = ""
      self.advance_offset(first + fence - self.offset, false)
    } else if opened_html != 0 {
      container = self.add_child(container, Html)
      self.tree.nodes[container].html_type = opened_html
    } else if setext != 0 {
      let has_content = self.resolve_reference_link_definitions(container)
      if has_content {
        self.tree.nodes[container].kind = Heading
        self.tree.nodes[container].level = setext
        self.tree.nodes[container].setext = true
        self.advance_offset(self.line.length() - 1 - self.offset, false)
      }
    } else if thematic != 0 {
      container = self.add_child(container, ThematicBreak)
      self.advance_offset(self.line.length() - 1 - self.offset, false)
    } else if foot != 0 {
      // The label is what the references look it up by, kept as written: it is
      // the text between the caret and the bracket that closes it.
      container = self.add_child(container, FootnoteDefinition)
      let mut close = first + 2
      while @text.cu(text, close) != 0x5D {
        close = close + 1
      }
      self.tree.nodes[container].info = text
        .clamped_view(start=first + 2, end=close)
        .to_owned()
      self.advance_offset(first + foot - self.offset, false)
    } else if marker_matched {
      container = self.open_list_item(
        container,
        cont_type,
        marker.unwrap(),
        first,
      )
    } else if indented && !maybe_lazy && !self.blank {
      self.advance_offset(CODE_INDENT, true)
      container = self.add_child(container, Code)
      self.tree.nodes[container].fenced = false
      self.tree.nodes[container].fence_char = 0
      self.tree.nodes[container].fence_length = 0
      self.tree.nodes[container].fence_offset = 0
      self.tree.nodes[container].info = ""
    } else if !indented &&
      cont_type == Paragraph &&
      self.flavor.tables &&
      @text.scan_table_start(text, first) != 0 {
      let table = self.open_table(container)
      if table < 0 {
        break
      }
      container = table
    } else if !indented && cont_type == Table {
      let row = self.open_table_row(container)
      if row < 0 {
        break
      }
      container = row
    } else if cont_type == Item {
      match self.take_task_marker() {
        Plain => break
        task => self.tree.nodes[container].task = task
      }
    } else {
      break
    }
    if accepts_lines(self.tree.nodes[container].kind) {
      break
    }
    cont_type = self.tree.nodes[container].kind
    maybe_lazy = false
  }
  container
}

///|
/// Open a list item, and the list around it when the item starts a new one.
fn BlockParser::open_list_item(
  self : BlockParser,
  container : Int32,
  cont_type : Kind,
  marker : Marker,
  first : Int32,
) -> Int32 {
  let mut container = container
  self.advance_offset(first + marker.matched - self.offset, false)
  let save_partial = self.partial_tab
  let save_offset = self.offset
  let save_column = self.column
  while self.column - save_column <= 5 &&
        @text.is_space_or_tab(self.peek(self.offset)) {
    self.advance_offset(1, true)
  }
  let spaces = self.column - save_column
  let mut padding = 0
  if spaces >= 5 || spaces < 1 || @text.is_line_end(self.peek(self.offset)) {
    padding = marker.matched + 1
    self.offset = save_offset
    self.column = save_column
    self.partial_tab = save_partial
    if spaces > 0 {
      self.advance_offset(1, true)
    }
  } else {
    padding = marker.matched + spaces
  }
  let marker_offset = self.indent
  if cont_type != List ||
    !lists_match(self.tree.nodes[container].shape, marker.shape) {
    container = self.add_child(container, List)
    self.tree.nodes[container].shape = marker.shape
    self.tree.nodes[container].marker_offset = marker_offset
    self.tree.nodes[container].padding = padding
  }
  container = self.add_child(container, Item)
  self.tree.nodes[container].shape = marker.shape
  self.tree.nodes[container].marker_offset = marker_offset
  self.tree.nodes[container].padding = padding
  container
}

///|
