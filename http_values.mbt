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
/// Split any other header at commas outside quoted text. Empty items and the
/// whitespace around items carry no meaning in a header list.
fn loose_items(raw : Array[String]) -> Array[String] {
  let items = []
  for text in raw {
    let buf = StringBuilder()
    let mut quoted = false
    let mut escape = false
    let push = fn() {
      let item = buf.to_string().trim().to_owned()
      if !item.is_empty() {
        items.push(item)
      }
      buf.reset()
    }
    for c in text {
      if escape {
        escape = false
      } else if quoted && c == '\\' {
        escape = true
      } else if c == '"' {
        quoted = !quoted
      } else if c == ',' && !quoted {
        push()
        continue
      }
      buf.write_char(c)
    }
    push()
  }
  items
}

///|
/// Dates and cookies contain commas that do not separate items. Known list
/// headers have their own delimiter rules in header_values.
fn loose_list(key : String) -> Bool {
  match key {
    "date"
    | "server"
    | "set-cookie"
    | "expires"
    | "last-modified"
    | "retry-after"
    | "if-modified-since"
    | "if-unmodified-since"
    | "content-type" => false
    _ => !list_header(key)
  }
}

///|
fn list_header(key : String) -> Bool {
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
    | "access-control-expose-headers"
    | "access-control-request-headers" => true
    _ => false
  }
}

///|
/// The official verifier applies a rule to each item of these headers. Rules
/// on any other header see its whole text.
fn item_rules(key : String) -> Bool {
  match key {
    "connection"
    | "transfer-encoding"
    | "content-encoding"
    | "content-language"
    | "accept-charset"
    | "link"
    | "via" => false
    _ => list_header(key)
  }
}

///|
fn header_values(
  key : String,
  raw : Array[String],
  at : String,
) -> Array[String] raise ContractError {
  if !list_header(key) {
    return raw.map(s => s.trim().to_owned())
  }
  let result = []
  for s in raw {
    for item in split_field(s, ',', key, at) {
      result.push(item)
    }
  }
  result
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
  if header &&
    groups.is_empty() &&
    loose_list(key) &&
    loose_items(expected) == loose_items(actual) {
    return
  }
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
    if item_rules(key) {
      let fixed = groups.any(g => g.rules.any(r => r is Equal))
      if right.is_empty() || (fixed && left.length() != right.length()) {
        out.push({ path: at, reason: "value count differs", })
      }
      let first = left.get(0).unwrap_or("")
      for i, text in right {
        let example = left.get(i).unwrap_or(first)
        compare(Json(example), Json(text), "\{at}/\{i}", groups, out)
      }
    } else {
      let whole = fn(raw : Array[String]) {
        Json(raw.map(s => s.trim().to_owned()).join(", "))
      }
      compare(whole(expected), whole(actual), at, groups, out)
    }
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
