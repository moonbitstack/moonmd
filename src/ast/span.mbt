// Source positions: line spans for top-level blocks and byte/line/col spans
// for AST nodes.

///|
/// A run of source lines, counted from one, that a block was read from.
pub(all) struct LineSpan {
  /// The first line of the run.
  first : Int32
  /// The last line of the run.
  last : Int32
}

///|
/// A lossless byte and 1-based line/column interval in the normalized source.
pub(all) struct Span {
  start_byte : Int32
  end_byte : Int32
  start_line : Int32
  start_col : Int32
  end_line : Int32
  end_col : Int32
}

///|
/// An empty span at the beginning of a document.
pub fn Span::empty() -> Span {
  {
    start_byte: 0,
    end_byte: 0,
    start_line: 1,
    start_col: 1,
    end_line: 1,
    end_col: 1,
  }
}

///|
/// Whether `self` contains `child` by byte offset.
pub fn Span::contains(self : Span, child : Span) -> Bool {
  self.start_byte <= child.start_byte && child.end_byte <= self.end_byte
}

///|
/// Length of this span in UTF-16 code units / bytes.
pub fn Span::len(self : Span) -> Int32 {
  if self.end_byte >= self.start_byte {
    self.end_byte - self.start_byte
  } else {
    0
  }
}

///|
/// Compute a `Span` from a byte range against precomputed line-start offsets.
pub fn span_of_range(
  starts : Array[Int32],
  start_byte : Int32,
  end_byte : Int32,
) -> Span {
  let (sl, sc) = line_col_of(starts, start_byte)
  let (el, ec) = line_col_of(starts, end_byte)
  {
    start_byte,
    end_byte,
    start_line: sl,
    start_col: sc,
    end_line: el,
    end_col: ec,
  }
}

///|
fn line_col_of(starts : Array[Int32], offset : Int32) -> (Int32, Int32) {
  if starts.is_empty() {
    return (1, offset + 1)
  }
  let mut low = 0
  let mut high = starts.length() - 1
  let mut found = 0
  while low <= high {
    let mid = (low + high) / 2
    if starts[mid] <= offset {
      found = mid
      low = mid + 1
    } else {
      high = mid - 1
    }
  }
  (found + 1, offset - starts[found] + 1)
}
