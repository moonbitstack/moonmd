///|
fn parse_list_marker(
  text : StringView,
  pos : Int32,
  interrupts : Bool,
) -> Marker? {
  let c = @text.cu(text, pos)
  if c == 0x2A || c == 0x2D || c == 0x2B {
    if !@text.is_ascii_space(@text.cu(text, pos + 1)) {
      return None
    }
    if interrupts {
      let mut i = pos + 1
      while @text.is_space_or_tab(@text.cu(text, i)) {
        i = i + 1
      }
      if @text.is_line_end(@text.cu(text, i)) {
        return None
      }
    }
    return Some(Marker::{ shape: Bullet(Int32::unsafe_to_char(c)), matched: 1, })
  }
  if !@text.is_digit(c) {
    return None
  }
  let mut i = pos
  let mut start = 0
  let mut digits = 0
  while digits < 9 && @text.is_digit(@text.cu(text, i)) {
    start = start * 10 + (@text.cu(text, i) - 0x30)
    i = i + 1
    digits = digits + 1
  }
  if interrupts && start != 1 {
    return None
  }
  let delimiter = @text.cu(text, i)
  if delimiter != 0x2E && delimiter != 0x29 {
    return None
  }
  if !@text.is_ascii_space(@text.cu(text, i + 1)) {
    return None
  }
  if interrupts {
    let mut j = i + 1
    while @text.is_space_or_tab(@text.cu(text, j)) {
      j = j + 1
    }
    if @text.is_line_end(@text.cu(text, j)) {
      return None
    }
  }
  Some(Marker::{
    shape: Ordered(start, Int32::unsafe_to_char(delimiter)),
    matched: i + 1 - pos,
  })
}

///|
/// Whether an item would continue the list it is being added to.
fn lists_match(list : ListShape, item : ListShape) -> Bool {
  match (list, item) {
    (Bullet(a), Bullet(b)) => a == b
    (Ordered(_, d1), Ordered(_, d2)) => d1 == d2
    _ => false
  }
}

///|
/// Whether the text at the current offset opens a task list item, and if so
/// whether it is checked. Moves the offset past the brackets.
fn BlockParser::take_task_marker(self : BlockParser) -> @ast.Task {
  if !self.flavor.task_lists || scan_task_marker(self.line[:], 0) == 0 {
    return Plain
  }
  if self.peek(self.offset) != 0x5B {
    return Plain
  }
  let inner = self.peek(self.offset + 1)
  if !(inner == 0x20 || inner == 0x78 || inner == 0x58) ||
    self.peek(self.offset + 2) != 0x5D {
    return Plain
  }
  self.advance_offset(3, false)
  if inner == 0x78 || inner == 0x58 {
    Checked
  } else {
    Unchecked
  }
}

///|
/// `spacechar* marker spacechar+ ("[ ]" | "[x]") spacechar+` at the very start
/// of the line.
fn scan_task_marker(text : StringView, start : Int32) -> Int32 {
  let mut i = start
  while @text.cu(text, i) == 0x20 ||
        @text.cu(text, i) == 0x09 ||
        @text.cu(text, i) == 0x0B ||
        @text.cu(text, i) == 0x0C {
    i = i + 1
  }
  let c = @text.cu(text, i)
  if c == 0x2A || c == 0x2D || c == 0x2B {
    i = i + 1
  } else {
    let mut digits = 0
    while @text.is_digit(@text.cu(text, i)) {
      digits = digits + 1
      i = i + 1
    }
    if digits == 0 || @text.cu(text, i) != 0x2E {
      return 0
    }
    i = i + 1
  }
  let mut spaces = 0
  while @text.cu(text, i) == 0x20 ||
        @text.cu(text, i) == 0x09 ||
        @text.cu(text, i) == 0x0B ||
        @text.cu(text, i) == 0x0C {
    spaces = spaces + 1
    i = i + 1
  }
  if spaces == 0 || @text.cu(text, i) != 0x5B {
    return 0
  }
  let inner = @text.cu(text, i + 1)
  if !(inner == 0x20 || inner == 0x78 || inner == 0x58) ||
    @text.cu(text, i + 2) != 0x5D {
    return 0
  }
  i = i + 3
  let mut trailing = 0
  while @text.cu(text, i) == 0x20 ||
        @text.cu(text, i) == 0x09 ||
        @text.cu(text, i) == 0x0B ||
        @text.cu(text, i) == 0x0C {
    trailing = trailing + 1
    i = i + 1
  }
  if trailing == 0 {
    return 0
  }
  i - start
}

///|
/// Open the containers this line starts, inside `container`.
