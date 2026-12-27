///|
/// A document that arrives in pieces, the way a model writes one: each block
/// is printed as soon as no later text can change it.
///
///     moon run src/examples/02-stream
#coverage.skip
fn main {
  let chunks = [
    "# Notes\n", "\n", "The first paragraph ", "is written in two chunks.\n", "\n",
    "- a list item\n", "- another\n", "\n", "```moonbit\n", "let answer = 42\n",
    "```\n",
  ]
  let stream = @moonmd.Stream::new()
  for chunk in chunks {
    let blocks = stream.feed(chunk[:])
    for block in blocks {
      println("settled: \{describe(block)}")
    }
  }
  for block in stream.finish() {
    println("at the end: \{describe(block)}")
  }
}

///|
fn describe(block : @moonmd.Block) -> String {
  match block {
    Heading(_) => "a heading"
    Paragraph(_) => "a paragraph"
    Code(_) => "a code block"
    List(_) => "a list"
    Quote(_) => "a quote"
    Table(_) => "a table"
    Html(_) => "raw HTML"
    Break => "a thematic break"
    Footnote(_) => "a footnote"
    Alert(_) => "an alert"
    Math(_) => "a math block"
    Directive(_) => "a directive"
    Custom(_) => "a custom block"
  }
}
