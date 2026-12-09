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
// Duplicate-key scan adapted from MetricStitch (Apache-2.0); see SOURCES.md.
// JSON syntax is validated before scanning, so quoted spans and braces are safe.
pub fn parse_json(source : String) -> Json raise ContractError {
  if source.length() > 1000000 {
    raise Invalid("JSON exceeds 1M code units")
  }
  let value = @json.parse(source[:], max_nesting_depth=32) catch {
    e => raise Invalid(e.to_string())
  }
  let stack : Array[Map[String, Bool]] = []
  let mut i = 0
  while i < source.length() {
    match source.code_unit_at(i) {
      '{' => {
        stack.push(Map([]))
        i += 1
      }
      '}' => {
        ignore(stack.pop())
        i += 1
      }
      '"' => {
        let start = i
        i += 1
        while source.code_unit_at(i) != '"' {
          if source.code_unit_at(i) == '\\' {
            i += 1
          }
          i += 1
        }
        i += 1
        let mut next = i
        while next < source.length() &&
              " \t\r\n".contains(source[next:next + 1]) {
          next += 1
        }
        if next < source.length() && source.code_unit_at(next) == ':' {
          let decoded = @json.parse(source[start:i]) catch {
            e => raise Invalid(e.to_string())
          }
          let key = string(decoded)
          let seen = stack[stack.length() - 1]
          if seen.contains(key) {
            raise Invalid("duplicate decoded JSON key")
          }
          seen[key] = true
        }
      }
      c =>
        if c == '-' || (c >= '0' && c <= '9') {
          let start = i
          while i < source.length() &&
                "-+0123456789.eE".contains(source[i:i + 1]) {
            i += 1
          }
          let token = source[start:i].to_owned()
          let digits = if token.has_prefix("-") {
            token.length() - 1
          } else {
            token.length()
          }
          if token == "-0" ||
            digits > 15 ||
            token.contains(".") ||
            token.contains("e") ||
            token.contains("E") {
            raise Invalid(
              "profile accepts only up to 15 decimal integer digits; negative zero/decimal/exponent/large values unsupported",
            )
          }
        } else {
          i += 1
        }
    }
  }
  check_numbers(value)
  value
}
