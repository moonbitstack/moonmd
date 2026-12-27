// The inline phase. One subject (the text of a leaf block) is scanned from left
// to right; the nodes produced are kept in a flat array linked both ways, so
// that emphasis and links can splice the list the way the specification's
// delimiter stack requires.

///|
let max_inline_nesting : Int32 = 128

///|
#derive(Eq)
priv enum InlineKind {
  TextNode
  CodeNode
  HtmlNode
  EmphNode
  StrongNode
  StrikeNode
  LinkNode
  ImageNode
  SoftBreakNode
  HardBreakNode
  FootnoteRefNode
  MathNode
  CustomNode
}

///|
priv struct InlineNode {
  mut kind : InlineKind
  mut parent : Int32
  mut first_child : Int32
  mut last_child : Int32
  mut next : Int32
  mut prev : Int32
  mut text : String
  /// How much of `text` is still in use: a delimiter run shrinks as it pairs up.
  mut text_len : Int32
  /// How tall the subtree under this node is: zero for a node with nothing
  /// inside it.
  mut nest : Int32
  title : String
}

///|
priv struct InlineTree {
  nodes : Array[InlineNode]
}

///|
fn InlineTree::new() -> InlineTree {
  let tree : InlineTree = { nodes: [], }
  tree.nodes.push(InlineNode::{
    kind: TextNode,
    parent: -1,
    first_child: -1,
    last_child: -1,
    next: -1,
    prev: -1,
    text: "",
    text_len: 0,
    nest: 0,
    title: "",
  })
  tree
}

///|
fn InlineTree::make(
  self : InlineTree,
  kind : InlineKind,
  text : String,
  text_len : Int32,
  title : String,
) -> Int32 {
  self.nodes.push(InlineNode::{
    kind,
    parent: -1,
    first_child: -1,
    last_child: -1,
    next: -1,
    prev: -1,
    text,
    text_len,
    nest: 0,
    title,
  })
  self.nodes.length() - 1
}

///|
fn InlineTree::append_child(
  self : InlineTree,
  parent : Int32,
  child : Int32,
) -> Unit {
  let last = self.nodes[parent].last_child
  self.nodes[child].parent = parent
  self.nodes[child].prev = last
  self.nodes[child].next = -1
  if last >= 0 {
    self.nodes[last].next = child
  } else {
    self.nodes[parent].first_child = child
  }
  self.nodes[parent].last_child = child
  let height = self.nodes[child].nest + 1
  if height > self.nodes[parent].nest {
    self.nodes[parent].nest = height
  }
}

///|
fn InlineTree::insert_after(
  self : InlineTree,
  index : Int32,
  node : Int32,
) -> Unit {
  let parent = self.nodes[index].parent
  let next = self.nodes[index].next
  self.nodes[node].parent = parent
  self.nodes[node].prev = index
  self.nodes[node].next = next
  self.nodes[index].next = node
  if next >= 0 {
    self.nodes[next].prev = node
  } else {
    self.nodes[parent].last_child = node
  }
}

///|
/// How tall the container that wraps the siblings between `first` and `last`
/// would be. Used before making one: the tree is walked again when it is turned
/// into `Inline` values and when it is written out, so a document that nests
/// deeper than the limit would run out of stack.
fn InlineTree::wraps_within_limit(
  self : InlineTree,
  first : Int32,
  last : Int32,
) -> Bool {
  let mut tallest = 0
  let mut node = self.nodes[first].next
  while node >= 0 && node != last {
    if self.nodes[node].nest > tallest {
      tallest = self.nodes[node].nest
    }
    node = self.nodes[node].next
  }
  tallest + 1 <= max_inline_nesting
}

///|
/// The same question for a container that takes everything after `first`.
fn InlineTree::takes_within_limit(self : InlineTree, first : Int32) -> Bool {
  let mut tallest = 0
  let mut node = self.nodes[first].next
  while node >= 0 {
    if self.nodes[node].nest > tallest {
      tallest = self.nodes[node].nest
    }
    node = self.nodes[node].next
  }
  tallest + 1 <= max_inline_nesting
}

///|
/// The text a node still shows, without the part a delimiter run has used up.
fn InlineTree::literal(self : InlineTree, index : Int32) -> StringView {
  let node = self.nodes[index]
  if node.text_len >= node.text.length() {
    node.text[:]
  } else {
    node.text[:].clamped_view(start=0, end=node.text_len)
  }
}

///|
/// Remove a node, giving its children to the parent of `keep_children_of` when
/// asked, or simply dropping it.
fn InlineTree::detach(self : InlineTree, index : Int32) -> Unit {
  let parent = self.nodes[index].parent
  if parent < 0 {
    return
  }
  let prev = self.nodes[index].prev
  let next = self.nodes[index].next
  if prev >= 0 {
    self.nodes[prev].next = next
  } else {
    self.nodes[parent].first_child = next
  }
  if next >= 0 {
    self.nodes[next].prev = prev
  } else {
    self.nodes[parent].last_child = prev
  }
  self.nodes[index].parent = -1
  self.nodes[index].prev = -1
  self.nodes[index].next = -1
}
