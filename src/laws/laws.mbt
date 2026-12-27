///|
pub fn clamp_heading_level(
  level : Int32,
) -> Int32 where {
  proof_ensure: r => valid_heading(r),
} {
  if level < 1 {
    1
  } else if level > 6 {
    6
  } else {
    level
  }
}

///|
pub fn remaining_nesting_depth(
  depth : Int32,
  limit : Int32,
) -> Int32 where {
  proof_require: depth >= 0 && limit >= 0 && depth <= limit,
  proof_ensure: r => r >= 0 && depth + r == limit,
} {
  limit - depth
}

///|
pub fn fence_close_valid(
  open_len : Int32,
  close_len : Int32,
) -> Bool where {
  proof_require: open_len >= 3 && close_len >= open_len,
  proof_ensure: r => r,
} {
  close_len >= 3 && open_len >= 3
}

///|
/// CommonMark Rule-of-3 emphasis delimiter matching guard: when either run can
/// both open and close, matching is forbidden if `(open_len + close_len) % 3 == 0`
/// unless both runs are themselves multiples of 3.
pub fn delim_triple_allowed(
  open_len : Int32,
  close_len : Int32,
  either_dual : Bool,
) -> Bool where {
  proof_require: open_len >= 1 && close_len >= 1,
  proof_ensure: r => {
    !either_dual || open_len % 3 == 0 || (open_len + close_len) % 3 != 0 || !r
  },
} {
  if !either_dual {
    true
  } else if open_len % 3 == 0 && close_len % 3 == 0 {
    true
  } else {
    (open_len + close_len) % 3 != 0
  }
}

///|
/// Streaming parser committed block count is monotonically non-decreasing.
pub fn stream_committed_monotonic(
  prev_count : Int32,
  emitted : Int32,
) -> Int32 where {
  proof_require: prev_count >= 0 &&
  emitted >= 0 &&
  prev_count <= 1000000 &&
  emitted <= 1000000,
  proof_ensure: r => r >= prev_count && r - emitted == prev_count,
} {
  prev_count + emitted
}

///|
/// Parent byte span containment law: a valid child span inside a parent span
/// implies parent validity and child length `<=` parent length.
pub fn span_contains_child(
  p_start : Int32,
  p_end : Int32,
  c_start : Int32,
  c_end : Int32,
) -> Bool where {
  proof_require: p_start >= 0 &&
  p_start <= c_start &&
  c_start <= c_end &&
  c_end <= p_end,
  proof_ensure: r => {
    r && valid_span(p_start, p_end) && c_end - c_start <= p_end - p_start
  },
} {
  p_start <= c_start && c_end <= p_end && c_start <= c_end
}
