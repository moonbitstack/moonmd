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
