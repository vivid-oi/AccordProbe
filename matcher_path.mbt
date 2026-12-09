///|
// Restricted exact Pact paths: $.object.field[0].field. Composite matchers and
// wildcards are intentionally refused rather than approximating cascading rules.
fn scalar_target(body : Json, path : String) -> String raise ContractError {
  if !path.has_prefix("$") {
    raise Invalid("matcher path must start with $")
  }
  let mut offset = 1
  let mut target = body
  let mut location = "/body"
  while offset < path.length() {
    match path.code_unit_at(offset) {
      '.' => {
        offset += 1
        let start = offset
        while offset < path.length() {
          let c = path.code_unit_at(offset)
          if !((c >= 'a' && c <= 'z') ||
            (c >= 'A' && c <= 'Z') ||
            (c >= '0' && c <= '9') ||
            c == '_') {
            break
          }
          offset += 1
        }
        if start == offset {
          raise Invalid(path + ": expected exact field name")
        }
        let key = path[start:offset].to_owned()
        guard target is Object(obj) && obj.get(key) is Some(value) else {
          raise Invalid(path + ": field not present in example body")
        }
        target = value
        location += "/" + pointer(key)
      }
      '[' => {
        offset += 1
        let start = offset
        let mut index = 0
        while offset < path.length() {
          let c = path.code_unit_at(offset)
          if c < '0' || c > '9' {
            break
          }
          // Body budget guarantees no supported array can have this many items.
          if index > 1000000 {
            raise Invalid(path + ": array index exceeds budget")
          }
          index = index * 10 + c.to_int() - 48
          offset += 1
        }
        if start == offset ||
          offset >= path.length() ||
          path.code_unit_at(offset) != ']' ||
          (offset - start > 1 && path.code_unit_at(start) == '0') {
          raise Invalid(path + ": expected canonical nonnegative [index]")
        }
        offset += 1
        guard target is Array(items) && items.get(index) is Some(value) else {
          raise Invalid(path + ": array element not present in example body")
        }
        target = value
        location += "/" + index.to_string()
      }
      _ => raise Invalid(path + ": unsupported matcher path syntax")
    }
  }
  guard target is (String(_) | True | False | Number(_)) else {
    raise Invalid(path + ": type matcher must target a scalar example")
  }
  location
}

///|
fn compile_matchers(
  body : Json,
  matchers : Map[String, Json],
) -> Map[String, Bool] raise ContractError {
  if matchers.length() > 256 {
    raise Invalid("too many matching rules")
  }
  let compiled : Map[String, Bool] = Map([])
  for path, rule in matchers {
    let group = object(rule, ["matchers", "combine"], "rule")
    if group.get("combine").unwrap_or(Json("AND")) != Json("AND") {
      raise Invalid("only AND supported")
    }
    guard req(group, "matchers") is [Object(m)] &&
      m.length() == 1 &&
      m.get("match") == Some(Json("type")) else {
      raise Invalid("only a single type matcher supported")
    }
    compiled[scalar_target(body, path)] = true
  }
  compiled
}
