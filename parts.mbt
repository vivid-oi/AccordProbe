///|
pub(all) enum Part {
  Request
  ResponsePart
  Message
}

///|
fn fields_of(
  m : Map[String, Json],
  k : String,
  path : String,
) -> Map[String, Json] raise ContractError {
  guard m.get(k).unwrap_or(Json::empty_object()) is Object(fields) else {
    raise Invalid(path + "/" + k + ": expected object")
  }
  fields
}

///|
fn lower_keys(
  m : Map[String, Json],
  base : String,
) -> Map[String, Json] raise ContractError {
  let result = Map([])
  for key, v in m {
    let k = key.to_lower()
    guard !result.contains(k) else {
      raise Invalid(base + "/" + pointer(key) + ": duplicate header")
    }
    result[k] = v
  }
  result
}

///|
fn category_values(
  m : Map[String, Json],
  category : String,
  rs : Map[String, Json],
  a : Map[String, Json],
  out : Array[Mismatch],
) -> Unit raise ContractError {
  let base = "/" + category + "/"
  let compiled : Map[String, Array[Group]] = Map([])
  for name, rule in rs {
    let loc = "/matchingRules" + base + pointer(name)
    let mut key = name
    let steps = []
    if !m.contains(key) && category != "metadata" && name.has_suffix("]") {
      let mut i = name.length() - 1
      while i > 0 && name.code_unit_at(i) != '[' {
        i -= 1
      }
      key = name[:i].to_owned()
      let suffix = parse_path("$" + name[i:].to_owned(), loc)
      guard suffix is [Index(_) | AnyIndex] else {
        raise Invalid(loc + ": invalid value index")
      }
      steps.push(suffix[0])
    }
    if !m.contains(key) {
      raise Invalid(loc + ": no example")
    }
    if !compiled.contains(key) {
      compiled[key] = []
    }
    let group = compile_group(steps, rule, loc)
    // Metadata values are JSON. Header and query values are always text.
    compiled[key].push(
      if category == "metadata" {
        group
      } else {
        group.over_text()
      },
    )
  }
  for key, v in m {
    let at = base + pointer(key)
    let group = compiled.get(key).unwrap_or([])
    guard a.get(key) is Some(av) else {
      out.push({ path: at, reason: "missing value", })
      continue
    }
    if category == "metadata" {
      if !(group.is_empty() && same_metadata_media(key, v, av)) {
        compare(v, av, at, group, out)
      }
      continue
    }
    let expected = string_list(v, at)
    let actual = string_list(av, at)
    compare_values(category, key, expected, actual, group, at, out)
  }
  if category == "query" {
    for k in a.keys() {
      if !m.contains(k) {
        out.push({
          path: base + pointer(k),
          reason: "unexpected query parameter",
        })
      }
    }
  }
}

///|
/// Compare a content type in message metadata like the HTTP header, so that a
/// provider may add a charset the example does not mention.
fn same_metadata_media(key : String, expected : Json, actual : Json) -> Bool {
  guard ["contenttype", "content-type"].contains(key.to_lower()) &&
    expected is String(e) &&
    actual is String(a) else {
    return false
  }
  header_matches("content-type", e, a) catch {
    _ => false
  }
}

///|
fn string_list(v : Json, path : String) -> Array[String] raise ContractError {
  match v {
    String(s) => [s]
    Array(items) => {
      let result = []
      for item in items {
        guard item is String(s) else {
          raise Invalid(path + ": expected strings")
        }
        result.push(s)
      }
      result
    }
    _ => raise Invalid(path + ": expected string or string array")
  }
}

///|
fn metadata_of(
  m : Map[String, Json],
  path : String,
) -> Map[String, Json] raise ContractError {
  if m.contains("metaData") && m.contains("metadata") {
    raise Invalid(path + ": duplicate message metadata")
  }
  fields_of(
    m,
    if m.contains("metaData") {
      "metaData"
    } else {
      "metadata"
    },
    path,
  )
}

///|
/// Compare decoded Pact V3 parts without requiring a live server.
pub fn match_part(
  kind : Part,
  expected : String,
  actual : String,
) -> Array[Mismatch] raise ContractError {
  compare_parts(kind, parse_json(expected), parse_json(actual))
}

///|
fn compare_parts(
  kind : Part,
  expected : Json,
  actual : Json,
  assumed_media~ : String = "",
) -> Array[Mismatch] raise ContractError {
  let allowed = match kind {
    Request => ["method", "path", "query", "headers", "body"]
    ResponsePart => ["status", "headers", "body", "method", "path", "query"]
    Message => ["metadata", "metaData", "contents"]
  }
  let a = object(actual, allowed, "/actual")
  allowed.push("matchingRules")
  if kind is ResponsePart {
    allowed.push("generators")
  }
  let e = object(expected, allowed, "/expected")
  let cats = match kind {
    Request => ["body", "header", "query", "path"]
    ResponsePart => ["body", "header"]
    Message => ["body", "metadata"]
  }
  let rs = active_rules(e, cats, "")
  let out = []
  let mut media = ""
  let mut actual_media = ""
  if kind is Message {
    let metadata = metadata_of(e, "/expected")
    if metadata.get("contentType") is Some(String(t)) {
      media = t
      if metadata_of(a, "/actual").get("contentType") is Some(String(value)) {
        actual_media = value
      }
    }
    category_values(
      metadata_of(e, "/expected"),
      "metadata",
      fields_of(rs, "metadata", "/matchingRules"),
      metadata_of(a, "/actual"),
      out,
    )
  } else {
    let h = lower_keys(
      fields_of(e, "headers", "/expected"),
      "/expected/headers",
    )
    let ah = lower_keys(fields_of(a, "headers", "/actual"), "/actual/headers")
    category_values(
      h,
      "header",
      lower_keys(
        fields_of(rs, "header", "/matchingRules"),
        "/matchingRules/header",
      ),
      ah,
      out,
    )
    if h.get("content-type") is Some(String(s) | [String(s)]) {
      media = s
      if ah.get("content-type") is Some(String(t) | [String(t)]) {
        actual_media = t
      }
    }
    if kind is Request ||
      e.contains("method") ||
      a.contains("method") ||
      e.contains("path") ||
      a.contains("path") ||
      e.contains("query") ||
      a.contains("query") {
      if (e.contains("method") || a.contains("method")) &&
        required_string(e, "method", "/expected").to_lower() !=
        required_string(a, "method", "/actual").to_lower() {
        out.push({ path: "/method", reason: "method differs", })
      }
      let path_rules = match rs.get("path") {
        Some(g) => [compile_group([], g, "/matchingRules/path")]
        None => []
      }
      if e.contains("path") || a.contains("path") || !path_rules.is_empty() {
        compare(
          Json(required_string(e, "path", "/expected")),
          Json(required_string(a, "path", "/actual")),
          "/path",
          path_rules,
          out,
        )
      }
      category_values(
        fields_of(e, "query", "/expected"),
        "query",
        fields_of(rs, "query", "/matchingRules"),
        fields_of(a, "query", "/actual"),
        out,
      )
    }
    if e.get("status") != a.get("status") {
      out.push({ path: "/status", reason: "status differs", })
    }
  }
  if media.is_empty() {
    media = assumed_media
  }
  let key = if kind is Message { "contents" } else { "body" }
  let path = "/" + key
  let body_rules = fields_of(rs, "body", "/matchingRules")
  guard e.get(key) is Some(body) else {
    if !body_rules.is_empty() {
      raise Invalid(path + ": missing example")
    }
    return out
  }
  let mime = media_name(media)
  if mime == "multipart/form-data" {
    let left = form_data(media, form_bytes(body, media, path))
    let groups = compile_matchers(left, body_rules, "/matchingRules/body")
    if a.get(key) is Some(v) && media_name(actual_media) == mime {
      let right = form_data(actual_media, form_bytes(v, actual_media, path))
      compare(left, right, path, groups, out, strict=true)
    } else {
      out.push({ path, reason: "missing multipart body or media type", })
    }
    return out
  }
  if form_media(mime) {
    guard body is String(sample) else {
      raise Invalid("/expected" + path + ": expected form text")
    }
    match a.get(key) {
      Some(String(text)) => match_form(sample, text, body_rules, path, out)
      None if sample.is_empty() && body_rules.is_empty() => ()
      _ => out.push({ path, reason: "missing form body", })
    }
    return out
  }
  media = media.to_lower()
  if binary_media(mime) {
    binary_part(body, a.get(key), body_rules, path, out)
    return out
  }
  if body is String(s) &&
    (media.contains("xml") || (media.is_empty() && s.has_prefix("<?xml"))) &&
    !s.is_empty() {
    guard a.get(key) is Some(String(t)) && !t.is_empty() else {
      out.push({ path, reason: "missing XML body", })
      return out
    }
    match_xml(s, t, body_rules, kind is Request, out)
    return out
  }
  let groups = compile_matchers(body, body_rules, "/matchingRules/body")
  if a.get(key) is Some(value) {
    compare(body, value, path, groups, out, strict=kind is Request)
  } else if !(body is (Null | String(""))) || !groups.is_empty() {
    out.push({ path, reason: "missing body", })
  }
  out
}
