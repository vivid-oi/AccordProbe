///|
#derive(Eq, Hash)
priv enum Step {
  Field(String)
  Index(Int32)
  AnyField
  AnyIndex
}

///|
fn parse_path(path : String, at : String) -> Array[Step] raise ContractError {
  guard path.has_prefix("$") && path.length() <= 2048 else {
    raise Invalid(at + ": expected a $ path within 2048 units")
  }
  let steps = []
  let mut i = 1
  while i < path.length() {
    if steps.length() >= 32 {
      raise Invalid(at + ": path depth exceeds 32")
    }
    let c = path.code_unit_at(i)
    i += 1
    if c == '.' {
      if i < path.length() && path.code_unit_at(i) == '*' {
        steps.push(AnyField)
        i += 1
        continue
      }
      let start = i
      while i < path.length() {
        let ch = path.code_unit_at(i)
        if !((ch >= 'a' && ch <= 'z') ||
          (ch >= 'A' && ch <= 'Z') ||
          (ch >= '0' && ch <= '9') ||
          ch == '_' ||
          ch == '-' ||
          ch == '@' ||
          ch == '#') {
          break
        }
        i += 1
      }
      guard i > start else { raise Invalid(at + ": expected field name") }
      steps.push(Field(path[start:i].to_owned()))
    } else if c == '[' && i < path.length() {
      let q = path.code_unit_at(i)
      if q == '*' {
        steps.push(AnyIndex)
        i += 1
      } else if q == '\'' || q == '"' {
        i += 1
        let mut name = ""
        let mut start = i
        while i < path.length() && path.code_unit_at(i) != q {
          if path.code_unit_at(i) == '\\' {
            name += path[start:i].to_owned()
            i += 1
            guard i < path.length() &&
              (path.code_unit_at(i) == q || path.code_unit_at(i) == '\\') else {
              raise Invalid(at + ": bad quoted escape")
            }
            start = i
          }
          i += 1
        }
        name += path[start:i].to_owned()
        steps.push(Field(name))
        i += 1
      } else {
        let start = i
        let mut n = 0
        while i < path.length() {
          let d = path.code_unit_at(i)
          if d < '0' || d > '9' {
            break
          }
          n = n * 10 + d.to_int() - 48
          guard n <= 1000000 else {
            raise Invalid(at + ": index exceeds budget")
          }
          i += 1
        }
        guard start < i && (i == start + 1 || q != '0') else {
          raise Invalid(at + ": invalid array index")
        }
        steps.push(Index(n))
      }
      guard i < path.length() && path.code_unit_at(i) == ']' else {
        raise Invalid(at + ": expected ]")
      }
      i += 1
    } else {
      raise Invalid(at + ": invalid path syntax")
    }
  }
  steps
}

///|
fn targets(body : Json, steps : Array[Step]) -> Array[Json] {
  let mut values = [body]
  for step in steps {
    let next = []
    for v in values {
      match (step, v) {
        (Field(k), Object(m)) => if m.get(k) is Some(x) { next.push(x) }
        (Index(i), Array(a)) => if a.get(i) is Some(x) { next.push(x) }
        (AnyField, Object(m)) =>
          for x in m.values() {
            next.push(x)
          }
        (AnyIndex, Array(a)) =>
          for x in a {
            next.push(x)
          }
        _ => ()
      }
    }
    values = next
  }
  values
}

///|
priv enum BodyRule {
  MapValues
  Like(Int32?, Int32?)
  Equal
  RegexText(@moonregex.Pattern)
  Calendar(Array[CalendarToken])
  Content(String)
  Includes(String)
  Numeric(String)
  NumericText(String)
  NullValue
  BooleanValue
}

///|
priv struct Group {
  steps : Array[Step]
  any : Bool
  rules : Array[BodyRule]
}

///|
/// Headers, queries, forms, XML attributes and XML text carry numbers as text.
fn Group::over_text(self : Group) -> Group {
  {
    ..self,
    rules: self.rules.map(r => {
      if r is Numeric(kind) {
        NumericText(kind)
      } else {
        r
      }
    }),
  }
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
fn compile_group(
  steps : Array[Step],
  raw : Json,
  at : String,
) -> Group raise ContractError {
  let g = object(raw, ["combine", "matchers"], at)
  let any = match g.get("combine") {
    Some(String("OR")) => true
    None | Some(String("AND")) => false
    _ => raise Invalid(at + "/combine: expected AND or OR")
  }
  guard req(g, "matchers", at) is Array(items) &&
    !items.is_empty() &&
    items.length() <= 32 else {
    raise Invalid(at + "/matchers: expected 1..32 matchers")
  }
  let rules = []
  for i, item in items {
    let p = at + "/matchers/" + i.to_string()
    guard item is Object(fields) else { raise Invalid(p + ": expected object") }
    let kind = if !fields.contains("match") &&
      (fields.contains("min") || fields.contains("max")) {
      "type"
    } else {
      required_string(fields, "match", p)
    }
    match kind {
      "type" => {
        ignore(object(item, ["match", "min", "max"], p))
        let min = array_bound(fields, "min", p)
        let max = array_bound(fields, "max", p)
        if min is Some(lo) && max is Some(hi) && lo > hi {
          raise Invalid(p + "/min: exceeds maximum")
        }
        rules.push(Like(min, max))
      }
      "regex" => {
        ignore(object(item, ["match", "regex"], p))
        let pattern = required_string(fields, "regex", p)
        rules.push(RegexText(unicode_pattern(pattern, p + "/regex")))
      }
      "date" | "time" | "datetime" | "timestamp" => {
        // Pact V3 writers name the format after the matcher, later ones "format".
        ignore(object(item, ["match", "format", kind], p))
        let format = if fields.contains("format") {
          required_string(fields, "format", p)
        } else if fields.contains(kind) {
          required_string(fields, kind, p)
        } else {
          match kind {
            "date" => "yyyy-MM-dd"
            "time" => "HH:mm:ss"
            _ => "yyyy-MM-dd'T'HH:mm:ssXXX"
          }
        }
        rules.push(Calendar(calendar_tokens(kind, format, p + "/format")))
      }
      "contentType" => {
        ignore(object(item, ["match", "value"], p))
        rules.push(
          Content(
            checked_type(required_string(fields, "value", p), p + "/value"),
          ),
        )
      }
      "include" => {
        ignore(object(item, ["match", "value"], p))
        rules.push(Includes(required_string(fields, "value", p)))
      }
      _ => {
        ignore(object(item, ["match"], p))
        rules.push(
          match kind {
            "values" => MapValues
            "equality" => Equal
            "integer" | "decimal" | "number" => Numeric(kind)
            "null" => NullValue
            "boolean" => BooleanValue
            _ => raise Invalid(p + "/match: unsupported matcher " + kind)
          },
        )
      }
    }
  }
  { steps, any, rules, }
}

///|
fn compile_matchers(
  body : Json,
  matchers : Map[String, Json],
  base : String,
) -> Array[Group] raise ContractError {
  guard matchers.length() <= 256 else {
    raise Invalid(base + ": expected at most 256 matching rules")
  }
  let groups : Array[Group] = []
  for path, rule in matchers {
    let at = base + "/" + pointer(path)
    let steps = parse_path(path, at)
    // A field path selects nothing in an array root. Like the official
    // verifier, leave the elements to literal comparison.
    if body is Array(_) && steps.get(0) is Some(Field(_)) {
      ignore(compile_group(steps, rule, at))
      continue
    }
    let examples = targets(body, steps)
    guard !examples.is_empty() else {
      raise Invalid(at + ": target absent from example")
    }
    if groups.any(g => g.steps == steps) {
      raise Invalid(at + ": duplicate matcher target")
    }
    let group = compile_group(steps, rule, at)
    for i, r in group.rules {
      if r is Like(lo, hi) &&
        (lo != None || hi != None) &&
        examples.any(v => !(v is Array(_))) {
        raise Invalid(at + "/matchers/\{i}: length bounds require arrays")
      }
    }
    groups.push(group)
  }
  groups
}

///|
/// Pact multiplies weights 2 (exact) and 1 (wildcard). Counting exact
/// segments preserves order without overflowing on deeply nested paths.
fn best_group(groups : Array[Group], path : Array[Step]) -> Group? {
  let mut best = None
  let mut score = -1
  let mut depth = -1
  for g in groups {
    if g.steps.length() > path.length() {
      continue
    }
    let mut weight = 0
    for i, step in g.steps {
      match (step, path[i]) {
        (AnyField, Field(_)) | (AnyIndex, Index(_)) => ()
        (x, y) if x == y => weight += 1
        _ => {
          weight = -1
          break
        }
      }
    }
    if weight >= 0 &&
      (weight > score || (weight == score && g.steps.length() > depth)) {
      best = Some(g)
      depth = g.steps.length()
      score = weight
    }
  }
  best
}
