///|
test "moonmd formal laws" {
  assert_eq(@laws.clamp_heading_level(0), 1)
  assert_eq(@laws.clamp_heading_level(9), 6)
  assert_eq(@laws.clamp_heading_level(3), 3)
  assert_eq(@laws.remaining_nesting_depth(4, 32), 28)
  assert_true(@laws.fence_close_valid(3, 4))
}
