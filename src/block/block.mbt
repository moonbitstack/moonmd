// The block phase: one line at a time, match the prefixes of the containers
// still open, open the containers this line starts, then hand what is left to
// the innermost one. The structure follows the two phase design the
// specification describes, with tabs measured in columns of four.

///|
/// The deepest a block may sit inside other blocks. Every container is walked
/// again when the tree is built and when it is written out, so a document that
/// nests deeper than this would run out of stack; past it the marker is left
/// in the text instead of opening one more container. A hundred is the depth
/// the other implementations settle on.
const MAX_NESTING : Int32 = 100

///|
/// The indentation that starts an indented code block.
const CODE_INDENT : Int32 = 4

///|
/// A marker found at the start of a line: what kind of list it belongs to, and
/// how wide the marker is.
priv struct Marker {
  shape : ListShape
  matched : Int32
}

///|
pub struct BlockParser {
  tree : Tree
  root : Int32
  mut current : Int32
  refs : Map[String, @inline.Reference]
  flavor : @ast.Flavor
  rules : @rule.RuleSet?
  mut line : String
  mut line_end : Int32
  mut offset : Int32
  mut column : Int32
  mut first_nonspace : Int32
  mut first_nonspace_column : Int32
  mut indent : Int32
  mut blank : Bool
  mut partial_tab : Bool
  mut line_number : Int32
}

///|
pub fn BlockParser::new(
  flavor : @ast.Flavor,
  rules? : @rule.RuleSet,
  refs : Map[String, @inline.Reference],
) -> BlockParser {
  let tree = Tree::new()
  {
    tree,
    root: 0,
    current: 0,
    refs,
    flavor,
    rules,
    line: "",
    line_end: 0,
    offset: 0,
    column: 0,
    first_nonspace: 0,
    first_nonspace_column: 0,
    indent: 0,
    blank: false,
    partial_tab: false,
    line_number: 0,
  }
}

///|
/// The code unit at `i` of the line being parsed, or zero past its end.
fn BlockParser::depth_limit(self : BlockParser) -> Int32 {
  if self.flavor.limits.max_depth > 0 {
    self.flavor.limits.max_depth
  } else {
    MAX_NESTING
  }
}

///|
fn BlockParser::peek(self : BlockParser, i : Int32) -> Int32 {
  @text.cu(self.line[:], i)
}

///|
/// Find the first character that is not a space or a tab from the current
/// offset, and with it the indentation of the line.
fn BlockParser::find_first_nonspace(self : BlockParser) -> Unit {
  let mut chars_to_tab = 4 - self.column % 4
  if self.first_nonspace <= self.offset {
    self.first_nonspace = self.offset
    self.first_nonspace_column = self.column
    while true {
      let c = self.peek(self.first_nonspace)
      if c == 0x20 {
        self.first_nonspace = self.first_nonspace + 1
        self.first_nonspace_column = self.first_nonspace_column + 1
        chars_to_tab = chars_to_tab - 1
        if chars_to_tab == 0 {
          chars_to_tab = 4
        }
      } else if c == 0x09 {
        self.first_nonspace = self.first_nonspace + 1
        self.first_nonspace_column = self.first_nonspace_column + chars_to_tab
        chars_to_tab = 4
      } else {
        break
      }
    }
  }
  self.indent = self.first_nonspace_column - self.column
  let c = self.peek(self.first_nonspace)
  self.blank = c == 0x0A || c == 0x0D || c == 0
}

///|
/// Move the offset forward by `count` code units, or by `count` columns when
/// `columns` is set, in which case a tab may be taken in part.
fn BlockParser::advance_offset(
  self : BlockParser,
  count : Int32,
  columns : Bool,
) -> Unit {
  let mut remaining = count
  while remaining > 0 {
    let c = self.peek(self.offset)
    if c == 0 {
      break
    }
    if c == 0x09 {
      let chars_to_tab = 4 - self.column % 4
      if columns {
        self.partial_tab = chars_to_tab > remaining
        let step = if remaining < chars_to_tab {
          remaining
        } else {
          chars_to_tab
        }
        self.column = self.column + step
        if !self.partial_tab {
          self.offset = self.offset + 1
        }
        remaining = remaining - step
      } else {
        self.partial_tab = false
        self.column = self.column + chars_to_tab
        self.offset = self.offset + 1
        remaining = remaining - 1
      }
    } else {
      self.partial_tab = false
      self.offset = self.offset + 1
      self.column = self.column + 1
      remaining = remaining - 1
    }
  }
}

///|
/// Append what is left of the line to a block's content.
fn BlockParser::add_line(self : BlockParser, index : Int32) -> Unit {
  if self.partial_tab {
    self.offset = self.offset + 1
    let chars_to_tab = 4 - self.column % 4
    for _ in 0..<chars_to_tab {
      self.tree.nodes[index].content.write_char(' ')
    }
  }
  let rest = self.line[:].clamped_view(start=self.offset, end=self.line_end)
  self.tree.nodes[index].content.write_view(rest)
}

///|
fn BlockParser::parse_block_quote_prefix(self : BlockParser) -> Bool {
  if self.indent <= 3 && self.peek(self.first_nonspace) == 0x3E {
    self.advance_offset(self.indent + 1, true)
    if @text.is_space_or_tab(self.peek(self.offset)) {
      self.advance_offset(1, true)
    }
    return true
  }
  false
}

///|
fn BlockParser::parse_item_prefix(self : BlockParser, index : Int32) -> Bool {
  let node = self.tree.nodes[index]
  if self.indent >= node.marker_offset + node.padding {
    self.advance_offset(node.marker_offset + node.padding, true)
    return true
  }
  if self.blank && node.first_child >= 0 {
    self.advance_offset(self.first_nonspace - self.offset, false)
    return true
  }
  false
}

///|
/// Match the prefix of a code block. The second value says whether the line
/// should still be processed: a closing fence ends it.
fn BlockParser::parse_code_block_prefix(
  self : BlockParser,
  index : Int32,
) -> (Bool, Bool) {
  let node = self.tree.nodes[index]
  if !node.fenced {
    if self.indent >= CODE_INDENT {
      self.advance_offset(CODE_INDENT, true)
      return (true, true)
    }
    if self.blank {
      self.advance_offset(self.first_nonspace - self.offset, false)
      return (true, true)
    }
    return (false, true)
  }
  let mut matched = 0
  if self.indent <= 3 && self.peek(self.first_nonspace) == node.fence_char {
    matched = scan_close_code_fence(self.line[:], self.first_nonspace)
  }
  if matched >= node.fence_length {
    self.advance_offset(matched, false)
    self.tree.nodes[index].last_line = self.line_number - 1
    self.current = self.finalize(index)
    return (false, false)
  }
  let mut i = node.fence_offset
  while i > 0 && @text.is_space_or_tab(self.peek(self.offset)) {
    self.advance_offset(1, true)
    i = i - 1
  }
  (true, true)
}

///|
fn BlockParser::parse_html_block_prefix(
  self : BlockParser,
  index : Int32,
) -> Bool {
  match self.tree.nodes[index].html_type {
    1 | 2 | 3 | 4 | 5 => true
    _ => !self.blank
  }
}

///|
/// Walk down the containers still open and match this line against each. The
/// result is the deepest container the line belongs to, and whether every
/// prefix matched (a lazy continuation line is one that did not).
fn BlockParser::check_open_blocks(self : BlockParser) -> (Int32, Bool) {
  let mut container = self.root
  let mut all_matched = true
  let mut should_continue = true
  let mut stopped = false
  while !stopped && self.tree.last_child_is_open(container) {
    container = self.tree.nodes[container].last_child
    self.find_first_nonspace()
    match self.tree.nodes[container].kind {
      Quote => if !self.parse_block_quote_prefix() { stopped = true }
      Item => if !self.parse_item_prefix(container) { stopped = true }
      Code => {
        let (matched, cont) = self.parse_code_block_prefix(container)
        should_continue = cont
        if !matched {
          stopped = true
        }
      }
      Heading => stopped = true
      Html => if !self.parse_html_block_prefix(container) { stopped = true }
      Paragraph => if self.blank { stopped = true }
      Table => if self.blank { stopped = true }
      FootnoteDefinition =>
        if self.indent >= CODE_INDENT {
          // The body is written under the definition; that much is dropped.
          self.advance_offset(CODE_INDENT, true)
        } else if !self.blank {
          stopped = true
        }
      _ => ()
    }
  }
  if stopped {
    all_matched = false
    container = self.tree.nodes[container].parent
    if container < 0 {
      container = self.root
    }
  }
  if !should_continue {
    return (-1, all_matched)
  }
  (container, all_matched)
}

///|
/// A bullet, `+`, `-` or `*`, or an ordered marker, at `pos`. `interrupts` says
/// a paragraph is open, which forbids markers that would leave it empty.
