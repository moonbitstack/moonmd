// Facade re-exports for syntax tree, flavor, extensions, renderers, pull
// events, streaming, and open plugin contracts.

///|
pub using @ast {
  type Align,
  type Alert,
  type AlertKind,
  type Block,
  type Break,
  type Code,
  type CustomBlock,
  type CustomInline,
  type Directive,
  type Flavor,
  type Footnote,
  type FootnoteRef,
  type Heading,
  type Inline,
  type Item,
  type Limits,
  type LineSpan,
  type Link,
  type ListBlock,
  type ListKind,
  type Node,
  type Refused,
  type Span,
  type Table,
  type Task,
  commonmark,
  default_limits,
  flavor,
  gfm,
}

///|
pub using @ext {
  type FrontKind,
  type Frontmatter,
  type LinkRef,
  type Section,
  type TocEntry,
  extract_frontmatter,
  is_mermaid,
  slugify,
  split_frontmatter,
}

///|
pub using @render {
  type FormatStyle,
  type SanitizePolicy,
  default_format,
  default_sanitize,
  is_safe_uri,
  sanitize_html,
}

///|
pub using @event {type MdEvent, type Tag, events_of, pull_events}

///|
pub using @stream {type Stream}

///|
pub using @rule {
  type RuleSet,
  trait BlockRule,
  trait InlineRule,
  trait Renderer,
}
