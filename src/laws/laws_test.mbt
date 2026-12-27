///|
test "heading, nesting, fence, delimiter, stream, and span laws" {
  assert_eq(@laws.clamp_heading_level(0), 1)
  assert_eq(@laws.clamp_heading_level(4), 4)
  assert_eq(@laws.clamp_heading_level(9), 6)
  assert_eq(@laws.remaining_nesting_depth(3, 8), 5)
  assert_true(@laws.fence_close_valid(3, 5))
  assert_false(@laws.delim_triple_allowed(1, 2, true))
  assert_true(@laws.delim_triple_allowed(3, 3, true))
  assert_true(@laws.delim_triple_allowed(1, 2, false))
  assert_eq(@laws.stream_committed_monotonic(4, 3), 7)
  assert_true(@laws.span_contains_child(2, 20, 5, 12))
}
