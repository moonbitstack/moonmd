// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "Document::sections splits preamble and headings with line spans" {
  let md =
    #|Intro paragraph.
    #|
    #|# Alpha *One*
    #|
    #|Body A.
    #|
    #|## Beta `code`
    #|
    #|Body B1.
    #|
    #|Body B2.
  let doc = @moonmd.parse(md)
  let secs = doc.sections()
  assert_eq(secs.length(), 3)
  assert_eq(secs[0].level, 0)
  assert_eq(secs[0].title, "")
  assert_eq(secs[0].blocks.length(), 1)
  assert_eq(secs[0].first_line, 1)
  assert_eq(secs[1].level, 1)
  assert_eq(secs[1].title, "Alpha One")
  assert_eq(secs[1].blocks.length(), 2)
  assert_eq(secs[1].first_line, 3)
  assert_eq(secs[2].level, 2)
  assert_eq(secs[2].title, "Beta code")
  assert_eq(secs[2].blocks.length(), 3)
}

///|
test "split_frontmatter handles YAML, TOML, CRLF, and absent/unclosed fences" {
  let yaml_doc = "---\nname: demo\nversion: 1\n---\n# Title\nBody"
  let (fm1, body1) = @moonmd.split_frontmatter(yaml_doc)
  assert_eq(fm1, Some("name: demo\nversion: 1\n"))
  assert_eq(body1.to_owned(), "# Title\nBody")

  let toml_doc = "+++\r\ntitle = \"hi\"\r\n+++\r\nHello"
  let (fm2, body2) = @moonmd.split_frontmatter(toml_doc)
  assert_eq(fm2, Some("title = \"hi\"\r\n"))
  assert_eq(body2.to_owned(), "Hello")

  let plain = "# No frontmatter\nText"
  let (fm3, body3) = @moonmd.split_frontmatter(plain)
  assert_eq(fm3, None)
  assert_eq(body3.to_owned(), plain)

  let unclosed = "---\nname: broken\n# Never closed"
  let (fm4, body4) = @moonmd.split_frontmatter(unclosed)
  assert_eq(fm4, None)
  assert_eq(body4.to_owned(), unclosed)
}
