///|
/// Respect quoted strings, quoted pairs, Link targets and nested comments.
fn split_field(
  s : String,
  sep : Char,
  key : String,
  at : String,
) -> Array[String] raise ContractError {
  let parts = []
  let buf = StringBuilder()
  let mut quoted = false
  let mut escape = false
  let mut angle = false
  let mut depth = 0
  for c in s {
    if escape {
      escape = false
    } else if (quoted || depth > 0) && c == '\\' {
      escape = true
    } else if depth > 0 {
      if c == '(' {
        depth += 1
      } else if c == ')' {
        depth -= 1
      }
    } else if c == '"' && !angle {
      quoted = !quoted
    } else if !quoted {
      if c == '<' && key == "link" {
        angle = true
      } else if c == '>' && angle {
        angle = false
      } else if c == '(' && !angle {
        depth = 1
      } else if c == sep && !angle {
        parts.push(buf.to_string().trim().to_owned())
        buf.reset()
        continue
      }
    }
    buf.write_char(c)
  }
  guard !quoted && !angle && depth == 0 && !escape else {
    raise Invalid(at + ": unclosed header delimiter")
  }
  parts.push(buf.to_string().trim().to_owned())
  parts
}

///|
fn media_parameters(
  text : String,
  at : String,
) -> Map[String, String] raise ContractError {
  let parts = split_field(text, ';', "", at)
  let result : Map[String, String] = { "": parts[0].to_lower() }
  let seen : Map[String, Bool] = { "": true }
  for i in 1..<parts.length() {
    let part = parts[i]
    let mut j = 0
    while j < part.length() && part.code_unit_at(j) != '=' {
      j += 1
    }
    guard j > 0 && j + 1 < part.length() else {
      raise Invalid(at + ": malformed media parameter")
    }
    let name = part[:j].trim().to_owned()
    let k = if name.to_lower() == "charset" { name } else { name.to_lower() }
    guard !seen.contains(name.to_lower()) else {
      raise Invalid(at + ": duplicate media parameter " + k)
    }
    seen[name.to_lower()] = true
    let mut v = part[j + 1:].trim().to_owned()
    if v.has_prefix("\"") && v.has_suffix("\"") && v.length() >= 2 {
      v = v[1:v.length() - 1].to_owned()
    }
    result[k] = if k.to_lower() == "charset" { v.to_lower() } else { v }
  }
  result
}

///|
fn header_matches(
  k : String,
  e : String,
  a : String,
) -> Bool raise ContractError {
  if k == "content-type" || (k == "accept" && e.contains("/")) {
    let left = media_parameters(e, "/expected/headers/" + pointer(k))
    let right = media_parameters(a, "/actual/headers/" + pointer(k))
    for name, v in left {
      if right.get(name) != Some(v) {
        return false
      }
    }
    return true
  }
  e == a
}

///|
fn header_values(
  key : String,
  raw : Array[String],
  at : String,
) -> Array[String] raise ContractError {
  match key {
    "accept"
    | "accept-encoding"
    | "accept-language"
    | "accept-charset"
    | "allow"
    | "cache-control"
    | "connection"
    | "content-encoding"
    | "content-language"
    | "link"
    | "vary"
    | "via"
    | "transfer-encoding"
    | "if-match"
    | "if-none-match"
    | "access-control-allow-headers"
    | "access-control-allow-methods"
    | "access-control-expose-headers" => {
      let result = []
      for s in raw {
        for item in split_field(s, ',', key, at) {
          result.push(item)
        }
      }
      result
    }
    _ => raw.map(s => s.trim().to_owned())
  }
}

///|
fn compare_values(
  category : String,
  key : String,
  expected : Array[String],
  actual : Array[String],
  groups : Array[Group],
  at : String,
  out : Array[Mismatch],
) -> Unit raise ContractError {
  let header = category == "header"
  let left = if header { header_values(key, expected, at) } else { expected }
  let right = if header { header_values(key, actual, at) } else { actual }
  let list = groups.any(g => {
    !g.steps.is_empty() ||
    g.rules.any(r => r is Like(lo, hi) && (lo != None || hi != None))
  })
  if list {
    for group in groups {
      if group.steps is [Index(i)] && i >= left.length() {
        raise Invalid(at + ": indexed matcher has no example")
      }
      if group.steps is [AnyIndex] && left.is_empty() {
        raise Invalid(at + ": wildcard has no example")
      }
    }
    compare(Json(left), Json(right), at, groups, out)
    return
  }
  if header && !groups.is_empty() {
    compare(Json(left.join(", ")), Json(right.join(", ")), at, groups, out)
    return
  }
  if left.length() != right.length() {
    out.push({ path: at, reason: "value count differs", })
  }
  for i, s in left {
    guard right.get(i) is Some(t) else { continue }
    if header && header_matches(key, s, t) {
      continue
    }
    compare(Json(s), Json(t), at + "/" + i.to_string(), groups, out)
  }
}
