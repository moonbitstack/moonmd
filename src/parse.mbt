// The entry points: `parse` (non-raising, depth-limited) and `parse_checked`
// (raises `Refused` when `Limits.max_bytes` or `Limits.max_depth` is exceeded).

///|
/// Parse a Markdown document.
///
/// ```mbt check
/// test {
///   let document = @moonmd.parse("# Title")
///   assert_eq(document.html(safe=false), "<h1>Title</h1>\n")
/// }
/// ```
pub fn parse(
  text : StringView,
  flavor~ : Flavor = flavor,
  rules? : RuleSet,
) -> Document {
  let normalized = @text.normalize_input(text)
  let lines = @text.split_lines(normalized)
  let refs : Map[String, @inline.Reference] = Map([])
  let (blocks, spans) = @block.parse_lines(lines, flavor, refs, rules?)
  Document::from_source(blocks, flavor, spans, normalized.length())
}

///|
/// Parse a Markdown document enforcing `flavor.limits` strictly, raising
/// `Refused` if the input exceeds `max_bytes` or container nesting exceeds
/// `max_depth`.
pub fn parse_checked(
  text : StringView,
  flavor~ : Flavor = flavor,
  rules? : RuleSet,
) -> Document raise Refused {
  if flavor.limits.max_bytes > 0 && text.length() > flavor.limits.max_bytes {
    raise TooLarge(size=text.length(), limit=flavor.limits.max_bytes)
  }
  let normalized = @text.normalize_input(text)
  let lines = @text.split_lines(normalized)
  if flavor.limits.max_depth > 0 {
    let max_seen = measure_quote_depth(lines)
    if max_seen > flavor.limits.max_depth {
      raise TooDeep(depth=max_seen, limit=flavor.limits.max_depth)
    }
  }
  let refs : Map[String, @inline.Reference] = Map([])
  let (blocks, spans) = @block.parse_lines(lines, flavor, refs, rules?)
  Document::from_source(blocks, flavor, spans, normalized.length())
}

///|
/// Fast upper-bound scan for nested blockquote depth (`> > >`).
fn measure_quote_depth(lines : Array[String]) -> Int32 {
  let mut max_d = 0
  for line in lines {
    let mut i = 0
    let mut d = 0
    let n = line.length()
    while i < n {
      let c = @text.cu(line[:], i)
      if c == 0x20 || c == 0x09 {
        i = i + 1
      } else if c == 0x3E {
        d = d + 1
        i = i + 1
      } else {
        break
      }
    }
    if d > max_d {
      max_d = d
    }
  }
  max_d
}
