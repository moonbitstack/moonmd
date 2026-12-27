// Policy-based HTML allowlist sanitizer (`SanitizePolicy`) defending against
// script/event injection, control-char and entity-encoded URI bypasses, and
// DOM clobbering.

///|
/// Policy controlling which tags, attributes, and URI schemes survive HTML
/// sanitization.
#derive(Eq)
pub(all) struct SanitizePolicy {
  allowed_tags : Array[String]
  allowed_attrs : Array[String]
  allowed_schemes : Array[String]
  id_prefix : String
  external_rel : String
}

///|
/// Default safe allowlist modeled after GitHub's HTML sanitization filter.
pub let default_sanitize : SanitizePolicy = {
  allowed_tags: [
    "a", "b", "blockquote", "br", "code", "dd", "del", "details", "div", "dl", "dt",
    "em", "h1", "h2", "h3", "h4", "h5", "h6", "hr", "i", "img", "input", "ins", "kbd",
    "li", "ol", "p", "pre", "q", "s", "section", "small", "span", "strong", "sub",
    "summary", "sup", "table", "tbody", "td", "tfoot", "th", "thead", "tr", "u",
    "ul",
  ],
  allowed_attrs: [
    "alt", "checked", "class", "colspan", "disabled", "href", "id", "name", "rel",
    "rowspan", "src", "start", "target", "title", "type",
  ],
  allowed_schemes: ["http", "https", "mailto"],
  id_prefix: "user-content-",
  external_rel: "noopener noreferrer",
}

///|
/// Resolve a `SanitizePolicy` with `@moonknob` three-layer precedence
/// (`Preset < Config < Flat`).
#callsite(autofill(loc))
pub fn SanitizePolicy::resolve(
  preset~ : SanitizePolicy = default_sanitize,
  config? : SanitizePolicy,
  id_prefix? : String,
  external_rel? : String,
  clash~ : @knob.OnClash[SanitizePolicy] = @knob.OnClash::Ignore,
  loc~ : SourceLoc,
) -> SanitizePolicy {
  let m = @knob.Merge::new(@knob.Wins::Extra)
  let base = match config {
    None => preset
    Some(c) =>
      {
        allowed_tags: m.pick(
          "allowed_tags",
          preset.allowed_tags,
          Some(c.allowed_tags),
        ),
        allowed_attrs: m.pick(
          "allowed_attrs",
          preset.allowed_attrs,
          Some(c.allowed_attrs),
        ),
        allowed_schemes: m.pick(
          "allowed_schemes",
          preset.allowed_schemes,
          Some(c.allowed_schemes),
        ),
        id_prefix: m.pick("id_prefix", preset.id_prefix, Some(c.id_prefix)),
        external_rel: m.pick(
          "external_rel",
          preset.external_rel,
          Some(c.external_rel),
        ),
      }
  }
  let merged : SanitizePolicy = {
    ..base,
    id_prefix: m.pick("id_prefix", base.id_prefix, id_prefix),
    external_rel: m.pick("external_rel", base.external_rel, external_rel),
  }
  m.settle(clash, base, merged, "SanitizePolicy::resolve", loc~)
}

///|
/// Strip ASCII control characters and whitespace from a URI before checking its
/// scheme, after decoding HTML character entities so `&#106;avascript:` is
/// caught.
pub fn is_safe_uri(
  raw : StringView,
  allowed_schemes~ : Array[String] = ["http", "https", "mailto"],
) -> Bool {
  let decoded = @text.html_unescape(raw)
  let cleaned = StringBuilder()
  for c in decoded {
    let cp = c.to_int()
    if cp > 0x20 && cp != 0x7F {
      cleaned.write_char(c)
    }
  }
  let norm = cleaned.to_string().to_lower()
  if norm.is_empty() ||
    norm.has_prefix("#") ||
    norm.has_prefix("/") ||
    norm.has_prefix("./") ||
    norm.has_prefix("../") ||
    norm.has_prefix("?") {
    return true
  }
  // Find scheme before any `/`, `?`, or `#`.
  let mut colon = -1
  let n = norm.length()
  let mut i = 0
  while i < n {
    let c = @text.cu(norm[:], i)
    if c == 0x3A {
      colon = i
      break
    }
    if c == 0x2F || c == 0x3F || c == 0x23 {
      return true
    }
    i = i + 1
  }
  if colon < 0 {
    return true
  }
  let scheme = norm.clamped_view(start=0, end=colon).to_owned()
  for s in allowed_schemes {
    if s.to_lower() == scheme {
      return true
    }
  }
  false
}

///|
fn list_has(items : Array[String], target : String) -> Bool {
  for item in items {
    if item == target {
      return true
    }
  }
  false
}

///|
/// Sanitize an HTML fragment against `policy`, dropping disallowed tags and
/// attributes, blocking unsafe URIs, prefixing `id`s, and hardening external
/// `<a>` links with `rel`.
pub fn sanitize_html(
  html : StringView,
  policy~ : SanitizePolicy = default_sanitize,
) -> String {
  let out = StringBuilder()
  let n = html.length()
  let mut i = 0
  let mut drop_tag = ""
  while i < n {
    if @text.cu(html, i) != 0x3C {
      if drop_tag.is_empty() {
        out.write_char(@text.char_at(html, i))
      }
      i = i + @text.char_at(html, i).utf16_len()
      continue
    }
    // Find end of tag.
    let mut j = i + 1
    let mut quote = 0
    while j < n {
      let c = @text.cu(html, j)
      if quote != 0 {
        if c == quote {
          quote = 0
        }
      } else if c == 0x22 || c == 0x27 {
        quote = c
      } else if c == 0x3E {
        break
      }
      j = j + 1
    }
    if j >= n {
      if drop_tag.is_empty() {
        out.write_string("&lt;")
      }
      i = i + 1
      continue
    }
    let raw_tag = html.clamped_view(start=i + 1, end=j)
    let is_close = raw_tag.length() > 0 && @text.cu(raw_tag, 0) == 0x2F
    let mut p = if is_close { 1 } else { 0 }
    while p < raw_tag.length() && @text.is_space_or_tab(@text.cu(raw_tag, p)) {
      p = p + 1
    }
    let name_start = p
    while p < raw_tag.length() &&
          (@text.is_alnum(@text.cu(raw_tag, p)) || @text.cu(raw_tag, p) == 0x2D) {
      p = p + 1
    }
    let tag_name = raw_tag
      .clamped_view(start=name_start, end=p)
      .to_lower()
      .to_owned()
    if tag_name.is_empty() {
      i = j + 1
      continue
    }
    if !drop_tag.is_empty() {
      if is_close && tag_name == drop_tag {
        drop_tag = ""
      }
      i = j + 1
      continue
    }
    if !list_has(policy.allowed_tags, tag_name) {
      if !is_close && (tag_name == "script" || tag_name == "style") {
        drop_tag = tag_name
      }
      i = j + 1
      continue
    }
    if is_close {
      out.write_string("</")
      out.write_string(tag_name)
      out.write_char('>')
      i = j + 1
      continue
    }
    let attrs_raw = raw_tag.clamped_view(start=p, end=raw_tag.length())
    let cleaned = sanitize_attrs(tag_name, attrs_raw, policy)
    let self_close = attrs_raw.length() > 0 &&
      @text.cu(attrs_raw, attrs_raw.length() - 1) == 0x2F
    out.write_char('<')
    out.write_string(tag_name)
    out.write_string(cleaned)
    if self_close {
      out.write_string(" /")
    }
    out.write_char('>')
    i = j + 1
  }
  out.to_string()
}

///|
fn sanitize_attrs(
  tag : String,
  raw : StringView,
  policy : SanitizePolicy,
) -> String {
  let out = StringBuilder()
  let n = raw.length()
  let mut i = 0
  let mut is_external_link = false
  let mut has_rel = false
  while i < n {
    while i < n &&
          (@text.is_ascii_space(@text.cu(raw, i)) || @text.cu(raw, i) == 0x2F) {
      i = i + 1
    }
    if i >= n {
      break
    }
    let a_start = i
    while i < n &&
          @text.cu(raw, i) != 0x3D &&
          !@text.is_ascii_space(@text.cu(raw, i)) &&
          @text.cu(raw, i) != 0x2F {
      i = i + 1
    }
    let attr = raw.clamped_view(start=a_start, end=i).to_lower().to_owned()
    while i < n && @text.is_space_or_tab(@text.cu(raw, i)) {
      i = i + 1
    }
    let mut val = ""
    let mut has_val = false
    if i < n && @text.cu(raw, i) == 0x3D {
      has_val = true
      i = i + 1
      while i < n && @text.is_space_or_tab(@text.cu(raw, i)) {
        i = i + 1
      }
      if i < n && (@text.cu(raw, i) == 0x22 || @text.cu(raw, i) == 0x27) {
        let q = @text.cu(raw, i)
        i = i + 1
        let vs = i
        while i < n && @text.cu(raw, i) != q {
          i = i + 1
        }
        val = raw.clamped_view(start=vs, end=i).to_owned()
        if i < n {
          i = i + 1
        }
      } else {
        let vs = i
        while i < n && !@text.is_ascii_space(@text.cu(raw, i)) {
          i = i + 1
        }
        val = raw.clamped_view(start=vs, end=i).to_owned()
      }
    }
    if attr.has_prefix("on") || !list_has(policy.allowed_attrs, attr) {
      continue
    }
    if attr == "href" || attr == "src" {
      if !is_safe_uri(val[:], allowed_schemes=policy.allowed_schemes) {
        continue
      }
      if tag == "a" && attr == "href" {
        let low = val.to_lower()
        if low.has_prefix("http://") || low.has_prefix("https://") {
          is_external_link = true
        }
      }
    }
    if attr == "id" &&
      !policy.id_prefix.is_empty() &&
      !val.has_prefix(policy.id_prefix) {
      val = policy.id_prefix + val
    }
    if attr == "rel" {
      has_rel = true
    }
    out.write_char(' ')
    out.write_string(attr)
    if has_val {
      out.write_string("=\"")
      @text.write_html_escaped(out, @text.html_unescape(val[:])[:])
      out.write_char('"')
    }
  }
  if is_external_link && !has_rel && !policy.external_rel.is_empty() {
    out.write_string(" rel=\"")
    @text.write_html_escaped(out, policy.external_rel[:])
    out.write_char('"')
  }
  out.to_string()
}
