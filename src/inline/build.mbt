// Turning the inline scratch tree into public `@ast.Inline` values.

///|
/// The inlines inside `parent`, in order. Empty text nodes are dropped.
fn materialize_inlines(
  tree : InlineTree,
  parent : Int32,
  flavor : @ast.Flavor,
) -> Array[@ast.Inline] {
  let out : Array[@ast.Inline] = []
  let mut node = tree.nodes[parent].first_child
  while node >= 0 {
    let next = tree.nodes[node].next
    let current = tree.nodes[node]
    match current.kind {
      TextNode => {
        let text = tree.literal(node)
        if text.length() > 0 {
          out.push(Text(text.to_owned()))
        }
      }
      CodeNode => out.push(Code(current.text))
      HtmlNode => out.push(Html(current.text))
      MathNode => out.push(Math(current.text))
      CustomNode =>
        out.push(
          Custom({
            kind: current.title,
            payload: current.text,
            content: materialize_inlines(tree, node, flavor),
          }),
        )
      SoftBreakNode => out.push(Break(if flavor.breaks { Hard } else { Soft }))
      HardBreakNode => out.push(Break(Hard))
      EmphNode => out.push(Emphasis(materialize_inlines(tree, node, flavor)))
      StrongNode => out.push(Strong(materialize_inlines(tree, node, flavor)))
      StrikeNode => out.push(Strike(materialize_inlines(tree, node, flavor)))
      LinkNode =>
        out.push(
          Link({
            dest: current.text,
            title: current.title,
            content: materialize_inlines(tree, node, flavor),
          }),
        )
      ImageNode =>
        out.push(
          Image({
            dest: current.text,
            title: current.title,
            content: materialize_inlines(tree, node, flavor),
          }),
        )
      FootnoteRefNode =>
        out.push(FootnoteRef({ label: current.text, number: 0, ref_ix: 0, }))
    }
    node = next
  }
  out
}

///|
fn Subject::append_custom_inline(self : Subject, inl : @ast.Inline) -> Unit {
  let node = self.inline_to_node(inl)
  self.tree.append_child(self.root, node)
}

///|
fn Subject::inline_to_node(self : Subject, inl : @ast.Inline) -> Int32 {
  match inl {
    Text(s) => self.tree.make(TextNode, s, s.length(), "")
    Code(s) => self.tree.make(CodeNode, s, s.length(), "")
    Html(s) => self.tree.make(HtmlNode, s, s.length(), "")
    Math(s) => self.tree.make(MathNode, s, s.length(), "")
    Break(Soft) => self.tree.make(SoftBreakNode, "", 0, "")
    Break(Hard) => self.tree.make(HardBreakNode, "", 0, "")
    FootnoteRef(r) =>
      self.tree.make(FootnoteRefNode, r.label, r.label.length(), "")
    Emphasis(xs) => {
      let n = self.tree.make(EmphNode, "", 0, "")
      for x in xs {
        self.tree.append_child(n, self.inline_to_node(x))
      }
      n
    }
    Strong(xs) => {
      let n = self.tree.make(StrongNode, "", 0, "")
      for x in xs {
        self.tree.append_child(n, self.inline_to_node(x))
      }
      n
    }
    Strike(xs) => {
      let n = self.tree.make(StrikeNode, "", 0, "")
      for x in xs {
        self.tree.append_child(n, self.inline_to_node(x))
      }
      n
    }
    Link(link) => {
      let n = self.tree.make(
        LinkNode,
        link.dest,
        link.dest.length(),
        link.title,
      )
      for x in link.content {
        self.tree.append_child(n, self.inline_to_node(x))
      }
      n
    }
    Image(link) => {
      let n = self.tree.make(
        ImageNode,
        link.dest,
        link.dest.length(),
        link.title,
      )
      for x in link.content {
        self.tree.append_child(n, self.inline_to_node(x))
      }
      n
    }
    Custom(c) => {
      let n = self.tree.make(CustomNode, c.payload, c.payload.length(), c.kind)
      for x in c.content {
        self.tree.append_child(n, self.inline_to_node(x))
      }
      n
    }
  }
}
