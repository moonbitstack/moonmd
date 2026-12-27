// Open syntax and rendering extension contracts (`BlockRule`, `InlineRule`,
// `Renderer`) plus `RuleSet` registry.

///|
/// A custom block-level parsing rule. Return `Some((block, consumed_lines))`
/// when `lines[index]` starts this rule's construct, or `None` to pass.
pub(open) trait BlockRule {
  fn name(Self) -> String
  fn parse_block(
    Self,
    lines : ArrayView[String],
    index : Int32,
    flavor : @ast.Flavor,
  ) -> (@ast.Block, Int32)?
}

///|
/// A custom inline-level parsing rule. Return `Some((inline, consumed_units))`
/// when `input` at `pos` starts this rule's construct, or `None` to pass.
pub(open) trait InlineRule {
  fn name(Self) -> String
  fn parse_inline(Self, input : StringView, pos : Int32, flavor : @ast.Flavor) -> (
    @ast.Inline,
    Int32,
  )?
}

///|
/// A custom rendering backend accepting parsed blocks and flavor.
pub(open) trait Renderer {
  fn render_blocks(Self, blocks : Array[@ast.Block], flavor : @ast.Flavor) -> String
}

///|
/// An ordered registry of custom block and inline rules.
pub struct RuleSet {
  block_rules : Array[&BlockRule]
  inline_rules : Array[&InlineRule]
}

///|
/// Create an empty `RuleSet`.
pub fn RuleSet::new() -> RuleSet {
  { block_rules: [], inline_rules: [], }
}

///|
/// Register a custom `BlockRule` (mutating and returning `self` for chaining).
pub fn RuleSet::add_block(self : RuleSet, rule : &BlockRule) -> RuleSet {
  self.block_rules.push(rule)
  self
}

///|
/// Register a custom `InlineRule` (mutating and returning `self` for chaining).
pub fn RuleSet::add_inline(self : RuleSet, rule : &InlineRule) -> RuleSet {
  self.inline_rules.push(rule)
  self
}

///|
/// Whether no custom rules are registered.
pub fn RuleSet::is_empty(self : RuleSet) -> Bool {
  self.block_rules.is_empty() && self.inline_rules.is_empty()
}

///|
/// Try every registered inline rule at `pos`, returning the first match.
pub fn RuleSet::try_inline(
  self : RuleSet,
  input : StringView,
  pos : Int32,
  flavor : @ast.Flavor,
) -> (@ast.Inline, Int32)? {
  for rule in self.inline_rules {
    match rule.parse_inline(input, pos, flavor) {
      Some(hit) => return Some(hit)
      None => ()
    }
  }
  None
}

///|
/// Try every registered block rule at `index`, returning the first match.
pub fn RuleSet::try_block(
  self : RuleSet,
  lines : ArrayView[String],
  index : Int32,
  flavor : @ast.Flavor,
) -> (@ast.Block, Int32)? {
  for rule in self.block_rules {
    match rule.parse_block(lines, index, flavor) {
      Some(hit) => return Some(hit)
      None => ()
    }
  }
  None
}
