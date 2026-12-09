///|
pub suberror ContractError {
  Invalid(String)
}

///|
pub struct Contract {
  priv source : Json
}

///|
#derive(Debug, Eq, ToJson)
pub(all) struct Mismatch {
  path : String
  reason : String
}

///|
pub extend Mismatch with @debug.Debug::{to_repr}

///|
pub extend Mismatch with Eq::{equal, not_equal}

///|
pub extend Mismatch with ToJson::{to_json}

///|
fn object(
  value : Json,
  allowed : Array[String],
  path : String,
) -> Map[String, Json] raise ContractError {
  guard value is Object(obj) else { raise Invalid(path + ": expected object") }
  for key in obj.keys() {
    if !allowed.contains(key) {
      raise Invalid(path + "/" + key + ": unsupported field")
    }
  }
  obj
}

///|
fn req(obj : Map[String, Json], key : String) -> Json raise ContractError {
  guard obj.get(key) is Some(v) else { raise Invalid("missing " + key) }
  v
}

///|
fn string(value : Json) -> String raise ContractError {
  guard value is String(s) else { raise Invalid("expected string") }
  s
}

///|
fn pointer(s : String) -> String {
  s.replace_all(old="~", new="~0").replace_all(old="/", new="~1")
}

///|
fn check_numbers(value : Json) -> Unit raise ContractError {
  match value {
    Number(n, ..) =>
      if n.is_nan() || n.is_inf() || n.abs() > 9007199254740991.0 {
        raise Invalid(
          "numeric magnitude exceeds safe JSON profile; use decimal strings",
        )
      }
    Array(a) =>
      for v in a {
        check_numbers(v)
      }
    Object(o) =>
      for v in o.values() {
        check_numbers(v)
      }
    _ => ()
  }
}

///|
// parse_json admits exact bounded integers only, never rounded decimal tokens.
fn body_numbers(value : Json) -> Unit raise ContractError {
  match value {
    Number(n, ..) =>
      if n.floor() != n {
        raise Invalid("nonintegral body number unsupported")
      }
    Array(a) =>
      for v in a {
        body_numbers(v)
      }
    Object(o) =>
      for v in o.values() {
        body_numbers(v)
      }
    _ => ()
  }
}

///|
fn rules(response : Map[String, Json]) -> Map[String, Json] raise ContractError {
  let root = object(
    response.get("matchingRules").unwrap_or(Json::empty_object()),
    ["body"],
    "matchingRules",
  )
  guard root.get("body").unwrap_or(Json::empty_object()) is Object(body) else {
    raise Invalid("matchingRules/body: expected object")
  }
  body
}

///|
/// Compile an explicit Pact V3 GET/JSON profile. Unknown semantic fields and
/// unsupported rules reject the whole contract before any execution.
pub fn compile(source : String) -> Contract raise ContractError {
  let value = parse_json(source)
  let root = object(
    value,
    ["consumer", "provider", "interactions", "metadata"],
    "",
  )
  for key in ["consumer", "provider"] {
    let party = object(req(root, key), ["name"], key)
    if string(req(party, "name")).is_empty() {
      raise Invalid("empty party name")
    }
  }
  guard req(root, "metadata")
    is { "pactSpecification": { "version": String("3.0.0"), .. }, .. } else {
    raise Invalid("requires Pact specification 3.0.0")
  }
  guard req(root, "interactions") is Array(items) &&
    !items.is_empty() &&
    items.length() <= 256 else {
    raise Invalid("requires 1..256 interactions")
  }
  let seen : Map[String, Bool] = Map([])
  for item in items {
    let i = object(
      item,
      ["description", "request", "response", "providerStates"],
      "interaction",
    )
    let name = string(req(i, "description"))
    if name.is_empty() || seen.contains(name) {
      raise Invalid("empty/duplicate interaction description")
    }
    seen[name] = true
    let request = object(req(i, "request"), ["method", "path"], "request")
    if req(request, "method") != Json("GET") {
      raise Invalid("only GET supported")
    }
    let path = string(req(request, "path"))
    if !path.has_prefix("/") ||
      path.has_prefix("//") ||
      path.contains("?") ||
      path.contains("#") ||
      path.to_array().any(c => c <= ' ' || c == '\u007f' || c == '\\') {
      raise Invalid(
        "expected origin-relative path without query/fragment/control characters",
      )
    }
    let response = object(
      req(i, "response"),
      ["status", "body", "headers", "matchingRules"],
      "response",
    )
    guard req(response, "status") is Number(n, ..) &&
      n >= 100.0 &&
      n <= 599.0 &&
      n.floor() == n else {
      raise Invalid("invalid response status")
    }
    if response.get("headers") is Some(h) {
      let headers = object(
        h,
        ["Content-Type", "content-type"],
        "response/headers",
      )
      if headers.length() > 1 {
        raise Invalid("duplicate content-type")
      }
      for v in headers.values() {
        if string(v) != "application/json" {
          raise Invalid("only application/json supported")
        }
      }
    }
    let body = req(response, "body")
    body_numbers(body)
    let matchers = rules(response)
    if matchers.length() > 256 {
      raise Invalid("too many matching rules")
    }
    for path, rule in matchers {
      if !path.has_prefix("$.") ||
        path[2:].is_empty() ||
        path[2:]
        .to_owned()
        .to_array()
        .any(c => {
          !((c >= 'a' && c <= 'z') ||
          (c >= 'A' && c <= 'Z') ||
          (c >= '0' && c <= '9') ||
          c == '_')
        }) {
        raise Invalid("only direct $.field matcher paths supported")
      }
      let group = object(rule, ["matchers", "combine"], "rule")
      if group.get("combine").unwrap_or(Json("AND")) != Json("AND") {
        raise Invalid("only AND supported")
      }
      guard req(group, "matchers") is [Object(m)] &&
        m.length() == 1 &&
        m.get("match") == Some(Json("type")) else {
        raise Invalid("only a single type matcher supported")
      }
      guard body is Object(b) &&
        b.get(path[2:].to_owned()) is Some(String(_) | True | False | Number(_)) else {
        raise Invalid("type matcher must target a direct scalar example field")
      }
    }
    if i.get("providerStates") is Some(states) {
      guard states is Array(states) && states.length() <= 16 else {
        raise Invalid("providerStates must be a bounded array")
      }
      for state in states {
        let s = object(state, ["name", "params"], "providerState")
        if string(req(s, "name")).is_empty() {
          raise Invalid("empty provider state")
        }
        if s.get("params") is Some(p) {
          guard p is Object(_) else {
            raise Invalid("state params must be object")
          }
        }
      }
    }
  }
  { source: value, }
}

///|
pub fn Contract::encode(self : Contract) -> String {
  self.source.stringify()
}

///|
pub fn Contract::count(self : Contract) -> Int32 {
  guard self.source is { "interactions": Array(a), .. } else {
    abort("compiled")
  }
  a.length()
}

///|
pub fn Contract::interaction(
  self : Contract,
  index : Int32,
) -> Json raise ContractError {
  guard self.source is { "interactions": Array(a), .. } &&
    a.get(index) is Some(v) else {
    raise Invalid("interaction index out of range")
  }
  parse_json(v.stringify())
}

///|
fn compare(
  expected : Json,
  actual : Json,
  path : String,
  type_only : Bool,
  matchers : Map[String, Json],
  out : Array[Mismatch],
) -> Unit {
  if type_only {
    let same = match (expected, actual) {
      (String(_), String(_))
      | (True | False, True | False)
      | (Number(_), Number(_)) => true
      _ => false
    }
    if !same {
      out.push({ path, reason: "type differs", })
    }
    return
  }
  match (expected, actual) {
    (Object(e), Object(a)) => {
      if e.is_empty() && !a.is_empty() {
        out.push({ path, reason: "expected empty object", })
      }
      let keys = e.keys().collect()
      keys.sort_by((x, y) => x.lexical_compare(y))
      for key in keys {
        let next = path + "/" + pointer(key)
        match a.get(key) {
          None =>
            out.push({ path: next, reason: "required example field missing", })
          Some(v) =>
            compare(
              e[key],
              v,
              next,
              path == "/body" && matchers.contains("$." + key),
              matchers,
              out,
            )
        }
      }
    }
    (Array(e), Array(a)) => {
      if e.length() != a.length() {
        out.push({ path, reason: "array length differs", })
      }
      for j, v in e {
        if a.get(j) is Some(av) {
          compare(v, av, path + "/" + j.to_string(), false, matchers, out)
        }
      }
    }
    _ => if expected != actual { out.push({ path, reason: "value differs", }) }
  }
}

///|
/// Compare one actual response. Extra object members are allowed; arrays retain
/// order and exact length. Numbers and unsupported semantics never silently pass.
pub fn Contract::match_response(
  self : Contract,
  index : Int32,
  status : Int32,
  content_type : String,
  body : String,
) -> Array[Mismatch] raise ContractError {
  guard self.interaction(index) is { "response": Object(response), .. } else {
    abort("compiled")
  }
  let actual = parse_json(body)
  body_numbers(actual)
  let out : Array[Mismatch] = []
  if req(response, "status") != Json(status) {
    out.push({ path: "/status", reason: "status differs", })
  }
  if response.get("headers") is Some(Object(h)) &&
    !h.is_empty() &&
    content_type != "application/json" {
    out.push({
      path: "/headers/content-type",
      reason: "expected application/json",
    })
  }
  compare(req(response, "body"), actual, "/body", false, rules(response), out)
  out
}
