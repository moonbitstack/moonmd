// The syntax tree: block level first, then the inlines inside the leaves.

///|
/// How a table column lines up its cells, taken from the delimiter row.
pub(all) enum Align {
  Default
  Left
  Center
  Right
}

///|
/// A heading, `level` counting the ATX `#` marks or the setext underline.
pub(all) struct Heading {
  level : Int32
  content : Array[Inline]
}

///|
/// A code block, fenced or indented.
pub(all) struct Code {
  info : String
  text : String
  fenced : Bool
}

///|
/// What kind of list a `ListBlock` is.
pub(all) enum ListKind {
  Bullet(Char)
  Ordered(Int32, Char)
}

///|
/// Whether a list item is a task list item, and if so whether it is done.
pub(all) enum Task {
  Plain
  Unchecked
  Checked
}

///|
/// One item of a list, with the task marker that introduced it if any.
pub(all) struct Item {
  blocks : Array[Block]
  task : Task
}

///|
/// A list, with its items and whether it is tight.
pub(all) struct ListBlock {
  kind : ListKind
  tight : Bool
  items : Array[Item]
}

///|
/// A table: the alignment of each column, the header row, then the body rows.
pub(all) struct Table {
  align : Array[Align]
  head : Array[Array[Inline]]
  body : Array[Array[Array[Inline]]]
}

///|
/// A footnote, the body of one `[^label]:` definition.
pub(all) struct Footnote {
  label : String
  blocks : Array[Block]
  number : Int32
  backrefs : Int32
}

///|
/// A footnote reference, `[^label]`.
pub(all) struct FootnoteRef {
  label : String
  number : Int32
  ref_ix : Int32
}

///|
/// The five GitHub Alert callout kinds.
pub(all) enum AlertKind {
  Note
  Tip
  Important
  Warning
  Caution
}

///|
/// Canonical lowercase slug of an `AlertKind`.
pub fn AlertKind::name(self : AlertKind) -> String {
  match self {
    Note => "note"
    Tip => "tip"
    Important => "important"
    Warning => "warning"
    Caution => "caution"
  }
}

///|
/// Default display title of an `AlertKind`.
pub fn AlertKind::default_title(self : AlertKind) -> String {
  match self {
    Note => "Note"
    Tip => "Tip"
    Important => "Important"
    Warning => "Warning"
    Caution => "Caution"
  }
}

///|
/// A GitHub Alert block (`> [!NOTE] ...`).
pub(all) struct Alert {
  kind : AlertKind
  title : String
  blocks : Array[Block]
}

///|
/// A generic container directive (`:::name{attrs} ... :::`).
pub(all) struct Directive {
  name : String
  attrs : String
  body : String
  blocks : Array[Block]
}

///|
/// An extension block produced by a custom `BlockRule`.
pub(all) struct CustomBlock {
  kind : String
  payload : String
  blocks : Array[Block]
}

///|
/// An extension inline produced by a custom `InlineRule`.
pub(all) struct CustomInline {
  kind : String
  payload : String
  content : Array[Inline]
}

///|
/// A block level node.
pub(all) enum Block {
  Heading(Heading)
  Paragraph(Array[Inline])
  Code(Code)
  Quote(Array[Block])
  List(ListBlock)
  Table(Table)
  Html(String)
  Break
  Footnote(Footnote)
  Alert(Alert)
  Math(String)
  Directive(Directive)
  Custom(CustomBlock)
}

///|
/// A line break inside a paragraph.
pub(all) enum Break {
  Soft
  Hard
}

///|
/// The destination, title and content of a link or image.
pub(all) struct Link {
  dest : String
  title : String
  content : Array[Inline]
}

///|
/// An inline level node.
pub(all) enum Inline {
  Text(String)
  Code(String)
  Emphasis(Array[Inline])
  Strong(Array[Inline])
  Link(Link)
  Image(Link)
  Html(String)
  Strike(Array[Inline])
  Break(Break)
  FootnoteRef(FootnoteRef)
  Math(String)
  Custom(CustomInline)
}

///|
/// A node as `walk` hands it to its visitor: either a block or an inline.
pub(all) enum Node {
  Block(Block)
  Inline(Inline)
}
