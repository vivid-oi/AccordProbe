///|
pub suberror ContractError {
  Invalid(String)
}

///|
pub struct Contract {
  priv source : Json
  priv matchers : Array[Map[String, BodyRule]]
  priv requests : Array[RequestExample]
  priv response_media : Array[JsonMedia?]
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
    Number(_, repr=Some(token)) => ignore(exact_number(token))
    Number(_, repr=None) => abort("number representation not retained")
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
/// Compile an explicit Pact V3 HTTP/JSON profile. Unknown semantic fields and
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
  let compiled : Array[Map[String, BodyRule]] = []
  let requests : Array[RequestExample] = []
  let response_media : Array[JsonMedia?] = []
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
    requests.push(compile_request(req(i, "request")))
    let response = object(
      req(i, "response"),
      ["status", "body", "headers", "matchingRules"],
      "response",
    )
    let status = req(response, "status")
    guard status is Number(n, ..) &&
      !is_decimal(status) &&
      n >= 100.0 &&
      n <= 599.0 &&
      n.floor() == n else {
      raise Invalid("invalid response status")
    }
    response_media.push(compile_response_media(response.get("headers")))
    let body_rules = rules(response)
    match response.get("body") {
      Some(body) => compiled.push(compile_matchers(body, body_rules))
      None => {
        if !body_rules.is_empty() {
          raise Invalid("response body matching rules require an example body")
        }
        compiled.push(Map([]))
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
  { source: value, matchers: compiled, requests, response_media, }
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
  detached_json(self.interaction_source(index))
}

///|
fn Contract::interaction_source(
  self : Contract,
  index : Int32,
) -> Json raise ContractError {
  guard self.source is { "interactions": Array(a), .. } &&
    a.get(index) is Some(v) else {
    raise Invalid("interaction index out of range")
  }
  v
}

///|
fn compare(
  expected : Json,
  actual : Json,
  path : String,
  matchers : Map[String, BodyRule],
  out : Array[Mismatch],
) -> Unit raise ContractError {
  match matchers.get(path) {
    Some(ScalarType) => {
      compare_typed_scalar(expected, actual, path, out)
      return
    }
    Some(ArrayType(min, max)) => {
      compare_typed_array(expected, actual, path, min, max, out)
      return
    }
    Some(RegexText(regex)) => {
      if actual is String(text) {
        if text.length() > 65536 {
          raise Invalid(path + ": regex input exceeds 65536 code units")
        }
        if regex.execute(text) is Some(_) {
          return
        }
      }
      out.push({ path, reason: "string does not match regex", })
      return
    }
    Some(NumberType | IntegerType | DecimalType) as rule => {
      let matched = actual is Number(_) &&
        (match rule {
          Some(IntegerType) => !is_decimal(actual)
          Some(DecimalType) => is_decimal(actual)
          _ => true
        })
      if !matched {
        let wanted = match rule {
          Some(IntegerType) => "integer"
          Some(DecimalType) => "decimal"
          _ => "number"
        }
        out.push({ path, reason: "expected JSON " + wanted, })
      }
      return
    }
    None => ()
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
          Some(v) => compare(e[key], v, next, matchers, out)
        }
      }
    }
    (Array(e), Array(a)) => {
      if e.length() != a.length() {
        out.push({ path, reason: "array length differs", })
      }
      for j, v in e {
        if a.get(j) is Some(av) {
          compare(v, av, path + "/" + j.to_string(), matchers, out)
        }
      }
    }
    (Number(_, repr=Some(a)), Number(_, repr=Some(b))) =>
      if !equal_numeric_literals(a, b) {
        out.push({ path, reason: "numeric value or type differs", })
      }
    _ => if expected != actual { out.push({ path, reason: "value differs", }) }
  }
}

///|
/// Compare one response. Literal arrays retain order and exact length. Typed
/// arrays compare every element to the example and apply any length bounds.
pub fn Contract::match_response(
  self : Contract,
  index : Int32,
  status : Int32,
  content_type : String,
  body : String,
) -> Array[Mismatch] raise ContractError {
  guard self.interaction_source(index) is { "response": Object(response), .. } else {
    abort("compiled")
  }
  let out : Array[Mismatch] = []
  if req(response, "status") != Json(status) {
    out.push({ path: "/status", reason: "status differs", })
  }
  if self.response_media[index] is Some(expected) &&
    !matches_json_media(expected, content_type) {
    out.push({
      path: "/headers/content-type",
      reason: if expected is JsonUtf8 {
        "expected application/json with UTF-8 charset"
      } else {
        "expected application/json"
      },
    })
  }
  if response.get("body") is Some(expected) {
    if body.is_empty() {
      out.push({
        path: "/body",
        reason: "expected JSON body, received no content",
      })
    } else {
      let actual = parse_json(body)
      compare(expected, actual, "/body", self.matchers[index], out)
    }
  }
  out
}
