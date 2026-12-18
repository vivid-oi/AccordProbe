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
fn header_matches(k : String, e : String, a : String) -> Bool {
  if e == a {
    return true
  }
  if e.split(",").map(t => t.trim().to_owned()).collect() ==
    a.split(",").map(t => t.trim().to_owned()).collect() {
    return true
  }
  if k == "content-type" || (k == "accept" && e.contains("/")) {
    let left = e.to_lower().split(";").map(s => s.trim().to_owned()).collect()
    let right = a.to_lower().split(";").map(s => s.trim().to_owned()).collect()
    if left[0] != right[0] {
      return false
    }
    return left.all(s => right.contains(s))
  }
  false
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
  for key in rs.keys() {
    if !m.contains(key) {
      raise Invalid("/matchingRules" + base + pointer(key) + ": no example")
    }
  }
  for key, v in m {
    let at = base + pointer(key)
    let group = match rs.get(key) {
      Some(r) => [compile_group([], r, "/matchingRules" + at)]
      None => []
    }
    guard a.get(key) is Some(av) else {
      out.push({ path: at, reason: "missing value", })
      continue
    }
    if category == "metadata" {
      compare(v, av, at, group, out)
      continue
    }
    let expected = string_list(v, at)
    let actual = string_list(av, at)
    if expected.length() != actual.length() {
      out.push({ path: at, reason: "value count differs", })
    }
    for i, s in expected {
      guard actual.get(i) is Some(t) else { continue }
      if category == "header" && group.is_empty() && header_matches(key, s, t) {
        continue
      }
      compare(Json(s), Json(t), at + "/" + i.to_string(), group, out)
    }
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
) -> Array[Mismatch] raise ContractError {
  let allowed = match kind {
    Request => ["method", "path", "query", "headers", "body"]
    ResponsePart => ["status", "headers", "body", "method", "path", "query"]
    Message => ["metadata", "metaData", "contents"]
  }
  let a = object(actual, allowed, "/actual")
  allowed.push("matchingRules")
  let e = object(expected, allowed, "/expected")
  let cats = match kind {
    Request => ["body", "header", "query", "path"]
    ResponsePart => ["body", "header"]
    Message => ["body", "metadata"]
  }
  let rs = object(
    e.get("matchingRules").unwrap_or(Json::empty_object()),
    cats,
    "/matchingRules",
  )
  let out = []
  let mut media = ""
  if kind is Message {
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
    if h.get("content-type") is Some(String(s)) {
      media = s.to_lower()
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
  let key = if kind is Message { "contents" } else { "body" }
  let path = "/" + key
  let body_rules = fields_of(rs, "body", "/matchingRules")
  guard e.get(key) is Some(body) else {
    if !body_rules.is_empty() {
      raise Invalid(path + ": missing example")
    }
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
  let groups = compile_matchers(
    body,
    body_rules,
    "/matchingRules/body",
    whole=media.has_prefix("text/plain"),
  )
  if a.get(key) is Some(value) {
    compare(body, value, path, groups, out, strict=kind is Request)
  } else if !(body is (Null | String(""))) || !groups.is_empty() {
    out.push({ path, reason: "missing body", })
  }
  out
}
