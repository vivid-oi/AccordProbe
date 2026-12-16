///|
// Copy internal values without applying the untrusted input limits to reports
// or reserializing already validated contract data.
fn detached_json(value : Json) -> Json {
  match value {
    Array(items) => Json(items.map(detached_json))
    Object(fields) => {
      let copy : Map[String, Json] = Map([])
      for key, child in fields {
        copy[key] = detached_json(child)
      }
      Json(copy)
    }
    _ => value
  }
}

///|
// Some core versions switch to an iterative parser at their recursion limit.
// Enforce our own container budget before allocating a deeply nested value.
// The JSON parser below remains responsible for grammar and escape validation.
fn check_depth(source : String) -> Unit raise ContractError {
  let mut depth = 0
  let mut quoted = false
  let mut escaped = false
  for i in 0..<source.length() {
    let c = source.code_unit_at(i)
    if quoted {
      if escaped {
        escaped = false
      } else if c == '\\' {
        escaped = true
      } else if c == '"' {
        quoted = false
      }
    } else if c == '"' {
      quoted = true
    } else if c == '{' || c == '[' {
      depth += 1
      if depth > 32 {
        raise Invalid(
          "JSON nesting exceeds 32 containers at UTF-16 offset \{i}",
        )
      }
    } else if c == '}' || c == ']' {
      depth -= 1
    }
  }
}

///|
pub fn parse_json(source : String) -> Json raise ContractError {
  if source.length() > 1000000 {
    raise Invalid("JSON exceeds 1M code units")
  }
  check_depth(source)
  let value = @json.parse(
    source[:],
    reject_duplicate_keys=true,
    preserve_number_repr=true,
  ) catch {
    e => raise Invalid(e.to_string())
  }
  check_numbers(value) catch {
    Invalid(reason) if reason.has_prefix(":") =>
      raise Invalid("JSON number" + reason)
    Invalid(reason) => raise Invalid(reason)
  }
  value
}
