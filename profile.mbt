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
      raise Invalid(path + "/" + pointer(key) + ": unsupported field")
    }
  }
  obj
}

///|
fn req(
  obj : Map[String, Json],
  key : String,
  path : String,
) -> Json raise ContractError {
  guard obj.get(key) is Some(v) else {
    raise Invalid(path + "/" + key + ": missing required field")
  }
  v
}

///|
fn required_string(
  obj : Map[String, Json],
  key : String,
  path : String,
) -> String raise ContractError {
  guard req(obj, key, path) is String(s) else {
    raise Invalid(path + "/" + key + ": expected string")
  }
  s
}

///|
fn pointer(s : String) -> String {
  s.replace_all(old="~", new="~0").replace_all(old="/", new="~1")
}

///|
fn check_numbers(value : Json) -> Unit raise ContractError {
  match value {
    Number(_, repr=Some(token)) =>
      ignore(exact_number(token)) catch {
        Invalid(reason) => raise Invalid(": " + reason)
      }
    Number(_, repr=None) => abort("number representation not retained")
    Array(a) =>
      for index, v in a {
        check_numbers(v) catch {
          Invalid(reason) => raise Invalid("/" + index.to_string() + reason)
        }
      }
    Object(o) =>
      for key, v in o {
        check_numbers(v) catch {
          Invalid(reason) => raise Invalid("/" + pointer(key) + reason)
        }
      }
    _ => ()
  }
}

///|
fn rules(
  response : Map[String, Json],
  path : String,
) -> Map[String, Json] raise ContractError {
  let root = object(
    response.get("matchingRules").unwrap_or(Json::empty_object()),
    ["body"],
    path,
  )
  guard root.get("body").unwrap_or(Json::empty_object()) is Object(body) else {
    raise Invalid(path + "/body: expected object")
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
    let party = object(req(root, key, ""), ["name"], "/" + key)
    if required_string(party, "name", "/" + key).is_empty() {
      raise Invalid("/" + key + "/name: empty party name")
    }
  }
  guard req(root, "metadata", "")
    is { "pactSpecification": { "version": String("3.0.0"), .. }, .. } else {
    raise Invalid(
      "/metadata/pactSpecification/version: requires Pact specification 3.0.0",
    )
  }
  guard req(root, "interactions", "") is Array(items) &&
    !items.is_empty() &&
    items.length() <= 256 else {
    raise Invalid("/interactions: requires 1..256 interactions")
  }
  let seen : Map[String, Bool] = Map([])
  let compiled : Array[Map[String, BodyRule]] = []
  let requests : Array[RequestExample] = []
  let response_media : Array[JsonMedia?] = []
  for index, item in items {
    let base = "/interactions/" + index.to_string()
    let i = object(
      item,
      ["description", "request", "response", "providerStates"],
      base,
    )
    let name = required_string(i, "description", base)
    if name.is_empty() || seen.contains(name) {
      raise Invalid(
        base +
        "/description: expected a nonempty, unique interaction description",
      )
    }
    seen[name] = true
    requests.push(compile_request(req(i, "request", base), base + "/request"))
    let response_path = base + "/response"
    let response = object(
      req(i, "response", base),
      ["status", "body", "headers", "matchingRules"],
      response_path,
    )
    let status = req(response, "status", response_path)
    guard status is Number(n, ..) &&
      !is_decimal(status) &&
      n >= 100.0 &&
      n <= 599.0 &&
      n.floor() == n else {
      raise Invalid(
        response_path + "/status: expected an integer from 100 to 599",
      )
    }
    response_media.push(
      compile_response_media(
        response.get("headers"),
        response_path + "/headers",
      ),
    )
    let rule_path = response_path + "/matchingRules"
    let body_rules = rules(response, rule_path)
    match response.get("body") {
      Some(body) =>
        compiled.push(compile_matchers(body, body_rules, rule_path + "/body"))
      None => {
        if !body_rules.is_empty() {
          raise Invalid(
            response_path + "/body: matching rules require an example body",
          )
        }
        compiled.push(Map([]))
      }
    }
    if i.get("providerStates") is Some(states) {
      guard states is Array(states) && states.length() <= 16 else {
        raise Invalid(
          base + "/providerStates: expected an array of at most 16 states",
        )
      }
      for state_index, state in states {
        let state_path = base + "/providerStates/" + state_index.to_string()
        let s = object(state, ["name", "params"], state_path)
        if required_string(s, "name", state_path).is_empty() {
          raise Invalid(state_path + "/name: empty provider state")
        }
        if s.get("params") is Some(p) {
          guard p is Object(_) else {
            raise Invalid(state_path + "/params: expected object")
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
  if response["status"] != Json(status) {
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
      let actual = parse_json(body) catch {
        Invalid(reason) =>
          raise Invalid("/interactions/\{index}/response/body: " + reason)
      }
      compare(expected, actual, "/body", self.matchers[index], out)
    }
  }
  out
}
