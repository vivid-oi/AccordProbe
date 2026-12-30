///|
pub suberror ContractError {
  Invalid(String)
}

///|
struct Contract {
  source : Json
  matchers : Array[RuleIndex]
  requests : Array[RequestExample]
  response_media : Array[JsonMedia?]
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
/// Accept the fields that a Pact Broker adds to a contract it returns. They
/// describe storage and never change a verdict.
fn stored_object(
  value : Json,
  allowed : Array[String],
  path : String,
) -> Map[String, Json] raise ContractError {
  let fields = object(value, [..allowed, "_id", "_links", "createdAt"], path).copy()
  for key in ["_id", "_links", "createdAt"] {
    fields.remove(key)
  }
  fields
}

///|
/// Some Pact writers record an unused optional field as null. Outside the
/// strict profile it counts as absent.
fn drop_null(fields : Map[String, Json], keys : Array[String]) -> Unit {
  for key in keys {
    if fields.get(key) is Some(Null) {
      fields.remove(key)
    }
  }
}

///|
let categories : Array[String] = [
  "path", "query", "header", "body", "method", "status", "metadata",
]

///|
/// Leave out generator categories that hold nothing. An unknown category stays
/// and is refused by the caller.
fn active_generators(
  fields : Map[String, Json],
  path : String,
) -> Map[String, Json] raise ContractError {
  drop_null(fields, ["generators"])
  let result = Map([])
  for key, value in fields_of(fields, "generators", path) {
    let unused = match value {
      Null => true
      Object(rules) => rules.is_empty()
      _ => false
    }
    if !(unused && categories.contains(key)) {
      result[key] = value
    }
  }
  result
}

///|
/// Pact writers emit empty categories such as "path": {} or "status": {}.
/// Without matchers they add no rule.
fn active_rules(
  fields : Map[String, Json],
  allowed : Array[String],
  path : String,
) -> Map[String, Json] raise ContractError {
  let result = Map([])
  for key, value in fields_of(fields, "matchingRules", path) {
    let empty = match value {
      Object(rule) => rule.is_empty()
      _ => false
    }
    let unused = ["path", "method", "status"].contains(key) &&
      value is { "matchers": Array([]), .. }
    if !(empty && categories.contains(key)) && !unused {
      result[key] = value
    }
  }
  object(Json(result), allowed, path + "/matchingRules")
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
  let root = active_rules(response, ["body"], path)
  guard root.get("body").unwrap_or(Json::empty_object()) is Object(body) else {
    raise Invalid(path + "/matchingRules/body: expected object")
  }
  body
}

///|
/// Compile an explicit Pact V3 HTTP/JSON profile. Unknown semantic fields and
/// unsupported rules reject the whole contract before any execution.
pub fn compile(source : String) -> Contract raise ContractError {
  let value = parse_json(source)
  let root = stored_object(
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
  let compiled : Array[RuleIndex] = []
  let requests : Array[RequestExample] = []
  let response_media : Array[JsonMedia?] = []
  for index, item in items {
    let base = "/interactions/" + index.to_string()
    let i = stored_object(
      item,
      ["description", "request", "response", "providerStates"],
      base,
    )
    ignore(case_name(i, seen, base))
    requests.push(compile_request(req(i, "request", base), base + "/request"))
    let response_path = base + "/response"
    let response = object(
      req(i, "response", base),
      ["status", "body", "headers", "matchingRules", "generators"],
      response_path,
    )
    ignore(fields_of(response, "generators", response_path))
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
    let body_rules = rules(response, response_path)
    match response.get("body") {
      Some(body) =>
        compiled.push(
          rule_index(compile_matchers(body, body_rules, rule_path + "/body")),
        )
      None => {
        if !body_rules.is_empty() {
          raise Invalid(
            response_path + "/body: matching rules require an example body",
          )
        }
        compiled.push(rule_index([]))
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
      reason: if expected is JsonUtf8(_) {
        "expected application/json with UTF-8 charset"
      } else {
        "expected application/json"
      },
    })
  }
  if self.response_media[index] is None &&
    response.get("body") is Some(expected) &&
    !(expected is (Null | String(_))) &&
    !json_type(media_name(content_type)) {
    out.push({
      path: "/headers/content-type",
      reason: "expected application/json",
    })
  }
  if expects_no_body(response) {
    if !body.is_empty() {
      out.push({ path: "/body", reason: "expected an empty body", })
    }
  } else if response.get("body") is Some(expected) {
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
      compare_indexed(expected, actual, "/body", self.matchers[index], out)
    }
  }
  out
}
