///|
// Restricted exact Pact paths: $.object.field[0].field.
fn resolve_target(
  body : Json,
  path : String,
) -> (String, Json) raise ContractError {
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
  (location, target)
}

///|
priv enum BodyRule {
  ScalarType
  ArrayType(Int32, Int32?)
  RegexText(@string.Regex)
  NumberType
  IntegerType
  DecimalType
}

///|
fn typed_scalar(value : Json) -> Bool {
  value is (String(_) | True | False | Number(_))
}

///|
fn rule_fields(rule : Json, path : String) -> Json raise ContractError {
  let group = object(rule, ["matchers", "combine"], path)
  if group.get("combine").unwrap_or(Json("AND")) != Json("AND") {
    raise Invalid(path + "/combine: only AND supported")
  }
  guard req(group, "matchers", path) is [m] else {
    raise Invalid(path + "/matchers: expected one matcher")
  }
  m
}

///|
fn array_bound(
  fields : Map[String, Json],
  key : String,
  path : String,
) -> Int32? raise ContractError {
  match fields.get(key) {
    None => None
    Some(Number(n, ..) as value) if !is_decimal(value) &&
      n >= 0.0 &&
      n <= 1000000.0 &&
      n.floor() == n => Some(n.to_int())
    _ => raise Invalid(path + "/" + key + ": expected an integer in 0..1000000")
  }
}

///|
fn array_type_example(value : Json) -> Bool {
  match value {
    [Object(fields)] => !fields.is_empty() && fields.values().all(typed_scalar)
    [item] => typed_scalar(item)
    _ => false
  }
}

///|
fn compile_matchers(
  body : Json,
  matchers : Map[String, Json],
  base : String,
) -> Map[String, BodyRule] raise ContractError {
  if matchers.length() > 256 {
    raise Invalid(base + ": expected at most 256 matching rules")
  }
  let compiled : Map[String, BodyRule] = Map([])
  let element_rules : Array[(String, String)] = []
  for path, rule in matchers {
    let at = base + "/" + pointer(path)
    let raw = rule_fields(rule, at)
    let field = at + "/matchers/0"
    guard raw is { "match": String(kind), .. } else {
      raise Invalid(field + "/match: matcher requires a string match kind")
    }
    let wildcard = kind == "type" && path.has_suffix("[*]")
    let target_path = if wildcard {
      path[:path.length() - 3].to_owned()
    } else {
      path
    }
    let (location, target) = resolve_target(body, target_path) catch {
      Invalid(reason) => raise Invalid(at + ": " + reason)
    }
    if kind != "type" {
      match kind {
        "regex" => {
          let fields = object(raw, ["match", "regex"], field)
          guard target is String(_) else {
            raise Invalid(field + ": regex requires a string example")
          }
          compiled[location] = RegexText(
            compile_pact_regex(
              required_string(fields, "regex", field),
              field + "/regex",
            ),
          )
        }
        "integer" | "decimal" | "number" => {
          ignore(object(raw, ["match"], field))
          guard target is Number(_) else {
            raise Invalid(field + ": numeric matcher requires a number example")
          }
          compiled[location] = match kind {
            "integer" => IntegerType
            "decimal" => DecimalType
            _ => NumberType
          }
        }
        _ => raise Invalid(field + "/match: unsupported matcher " + kind)
      }
      continue
    }
    let fields = object(raw, ["match", "min", "max"], field)
    let min = array_bound(fields, "min", field)
    let max = array_bound(fields, "max", field)
    if wildcard {
      if min is Some(_) || max is Some(_) {
        raise Invalid(field + ": item type rules cannot declare length bounds")
      }
      element_rules.push((at, location))
      continue
    }
    if array_type_example(target) {
      let min = min.unwrap_or(0)
      if max is Some(max) && min > max {
        raise Invalid(field + "/min: array minimum exceeds maximum")
      }
      compiled[location] = ArrayType(min, max)
    } else if typed_scalar(target) && min is None && max is None {
      compiled[location] = ScalarType
    } else {
      raise Invalid(
        field +
        ": expected a scalar or a one-element array with a scalar or flat record example",
      )
    }
  }
  for (path, parent) in element_rules {
    guard compiled.get(parent) is Some(ArrayType(_, _)) else {
      raise Invalid(
        path + ": item wildcard requires a type rule on its parent array",
      )
    }
  }
  for path, rule in compiled {
    if rule is ArrayType(_, _) {
      let prefix = path + "/"
      for other in compiled.keys() {
        if other.has_prefix(prefix) {
          raise Invalid(
            base +
            ": overrides inside a typed array are unsupported at " +
            other,
          )
        }
      }
    }
  }
  compiled
}
