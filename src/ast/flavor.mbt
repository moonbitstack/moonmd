// Dialect flavor, parsing limits, and `@moonknob`-backed resolution.

///|
/// Resource limits enforced while parsing untrusted Markdown.
#derive(Eq)
pub(all) struct Limits {
  /// Maximum container nesting depth (`Quote`, `List`, `Footnote`).
  max_depth : Int32
  /// Maximum input size in UTF-16 code units (`0` means unlimited).
  max_bytes : Int32
}

///|
/// Default safe limits matching common browser/server budgets.
pub let default_limits : Limits = { max_depth: 128, max_bytes: 0, }

///|
/// Error raised by `parse_checked` when input exceeds configured `Limits`.
#derive(Eq)
pub(all) suberror Refused {
  TooDeep(depth~ : Int32, limit~ : Int32)
  TooLarge(size~ : Int32, limit~ : Int32)
}

///|
/// What a parser accepts beyond the CommonMark core.
#derive(Eq)
pub(all) struct Flavor {
  tables : Bool
  strikethrough : Bool
  autolinks : Bool
  task_lists : Bool
  tag_filter : Bool
  footnotes : Bool
  smart : Bool
  breaks : Bool
  alerts : Bool
  math : Bool
  directives : Bool
  limits : Limits
}

///|
/// CommonMark without any of the extensions.
pub let commonmark : Flavor = {
  tables: false,
  strikethrough: false,
  autolinks: false,
  task_lists: false,
  tag_filter: false,
  footnotes: false,
  smart: false,
  breaks: false,
  alerts: false,
  math: false,
  directives: false,
  limits: default_limits,
}

///|
/// CommonMark as GitHub reads it, with Alerts, math, and directives enabled.
pub let gfm : Flavor = {
  tables: true,
  strikethrough: true,
  autolinks: true,
  task_lists: true,
  tag_filter: true,
  footnotes: true,
  smart: false,
  breaks: false,
  alerts: true,
  math: true,
  directives: true,
  limits: default_limits,
}

///|
/// The preset `parse` uses when the caller does not pass one: `gfm`.
pub let flavor : Flavor = gfm

///|
/// Merge `config` and flat field overrides onto `preset` using `@moonknob`
/// precedence (`Preset < Config < Flat`).
#callsite(autofill(loc))
pub fn Flavor::resolve(
  preset~ : Flavor = gfm,
  config? : Flavor,
  tables? : Bool,
  strikethrough? : Bool,
  autolinks? : Bool,
  task_lists? : Bool,
  tag_filter? : Bool,
  footnotes? : Bool,
  smart? : Bool,
  breaks? : Bool,
  alerts? : Bool,
  math? : Bool,
  directives? : Bool,
  max_depth? : Int32,
  max_bytes? : Int32,
  clash~ : @knob.OnClash[Flavor] = @knob.OnClash::Ignore,
  loc~ : SourceLoc,
) -> Flavor {
  let m = @knob.Merge::new(@knob.Wins::Extra)
  let base = match config {
    None => preset
    Some(c) =>
      {
        tables: m.pick("tables", preset.tables, Some(c.tables)),
        strikethrough: m.pick(
          "strikethrough",
          preset.strikethrough,
          Some(c.strikethrough),
        ),
        autolinks: m.pick("autolinks", preset.autolinks, Some(c.autolinks)),
        task_lists: m.pick("task_lists", preset.task_lists, Some(c.task_lists)),
        tag_filter: m.pick("tag_filter", preset.tag_filter, Some(c.tag_filter)),
        footnotes: m.pick("footnotes", preset.footnotes, Some(c.footnotes)),
        smart: m.pick("smart", preset.smart, Some(c.smart)),
        breaks: m.pick("breaks", preset.breaks, Some(c.breaks)),
        alerts: m.pick("alerts", preset.alerts, Some(c.alerts)),
        math: m.pick("math", preset.math, Some(c.math)),
        directives: m.pick("directives", preset.directives, Some(c.directives)),
        limits: {
          max_depth: m.pick(
            "max_depth",
            preset.limits.max_depth,
            Some(c.limits.max_depth),
          ),
          max_bytes: m.pick(
            "max_bytes",
            preset.limits.max_bytes,
            Some(c.limits.max_bytes),
          ),
        },
      }
  }
  let merged : Flavor = {
    tables: m.pick("tables", base.tables, tables),
    strikethrough: m.pick("strikethrough", base.strikethrough, strikethrough),
    autolinks: m.pick("autolinks", base.autolinks, autolinks),
    task_lists: m.pick("task_lists", base.task_lists, task_lists),
    tag_filter: m.pick("tag_filter", base.tag_filter, tag_filter),
    footnotes: m.pick("footnotes", base.footnotes, footnotes),
    smart: m.pick("smart", base.smart, smart),
    breaks: m.pick("breaks", base.breaks, breaks),
    alerts: m.pick("alerts", base.alerts, alerts),
    math: m.pick("math", base.math, math),
    directives: m.pick("directives", base.directives, directives),
    limits: {
      max_depth: m.pick("max_depth", base.limits.max_depth, max_depth),
      max_bytes: m.pick("max_bytes", base.limits.max_bytes, max_bytes),
    },
  }
  m.settle(clash, base, merged, "Flavor::resolve", loc~)
}
