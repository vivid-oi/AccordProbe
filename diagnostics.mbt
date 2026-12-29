///|
fn rule_kind(rule : BodyRule) -> String {
  match rule {
    Like(_, _) => "type"
    MapValues => "values"
    Equal => "equality"
    RegexText(_) => "regex"
    Calendar(_) => "calendar"
    Includes(_) => "include"
    Content(_) => "contentType"
    Numeric(k) | NumericText(k) => k
    NullValue => "null"
    BooleanValue => "boolean"
  }
}

///|
fn RuleIndex::explain(self : RuleIndex, steps : Array[Step]) -> Json {
  let mut selected = self.select(steps)
  // Equality on an enclosing value decides before the rules below it.
  for n in 0..<steps.length() {
    if self.select(steps[:n].to_owned()) is Some(g) &&
      !g.any &&
      g.rules.any(r => r is Equal) {
      selected = Some(g)
      break
    }
  }
  guard selected is Some(group) else { return { "source": "literal" } }
  let mut weight = 2L
  let mut path = "$"
  for step in group.steps {
    match step {
      AnyField => path += ".*"
      AnyIndex => path += "[*]"
      Field(k) => {
        weight *= 2L
        path += "[" + Json(k).stringify() + "]"
      }
      Index(i) => {
        weight *= 2L
        path += "[\{i}]"
      }
    }
  }
  {
    "source": if steps.length() == group.steps.length() {
      "direct"
    } else {
      "inherited"
    },
    "path": path,
    "combine": if group.any {
      "OR"
    } else {
      "AND"
    },
    "weight": Json(weight.to_double()),
    "matchers": Json(group.rules.map(rule_kind)),
  }
}

///|
fn Contract::explain_path(
  self : Contract,
  index : Int32,
  path : String,
) -> Json raise ContractError {
  guard self.interaction_source(index)
    is { "response": { "body": example, .. }, .. } &&
    (path == "/body" || path.has_prefix("/body/")) else {
    return { "source": "http" }
  }
  let mut node = example
  let steps = []
  if path != "/body" {
    for token in path[6:].split("/") {
      let key = token
        .to_owned()
        .replace_all(old="~1", new="/")
        .replace_all(old="~0", new="~")
      match node {
        Array(items) => {
          let i = read_digits(key, 0, key.length())
          if i < 0 || items.is_empty() {
            return { "source": "literal" }
          }
          steps.push(Index(i))
          node = items.get(i).unwrap_or(items[0])
        }
        Object(m) => {
          steps.push(Field(key))
          if m.get(key) is Some(v) {
            node = v
          } else {
            let keys = m.keys().collect()
            keys.sort_by((x, y) => x.lexical_compare(y))
            if keys.is_empty() {
              return { "source": "literal" }
            }
            node = m[keys[0]]
          }
        }
        _ => return { "source": "literal" }
      }
    }
  }
  self.matchers[index].explain(steps)
}

///|
fn mismatch_code(path : String, reason : String) -> String {
  if path == "/status" {
    return "HTTP_STATUS"
  }
  if path.has_prefix("/headers/") || path.has_prefix("/header/") {
    return "HTTP_HEADER"
  }
  if reason.contains("missing") || reason.contains("no content") {
    return "MISSING"
  }
  if reason.contains("length") {
    return "CARDINALITY"
  }
  if reason.contains("regex") {
    return "PATTERN"
  }
  if reason.contains("type") || reason.has_prefix("expected JSON") {
    return "TYPE"
  }
  "VALUE"
}

///|
/// Bounded diagnostic view. Never includes request/response values, state
/// parameters, descriptions, regex text, provider errors or generator context.
pub fn Session::explain(
  self : Session,
  limit~ : Int32 = 100,
) -> Json raise ContractError {
  guard self.phase == 3 else { raise Invalid("session has pending work") }
  guard limit >= 1 && limit <= 1000 else {
    raise Invalid("diagnostic limit must be 1..1000")
  }
  let details : Array[Json] = []
  let mut count = 0
  let mut errors = 0
  let totals : Map[String, Int32] = Map([])
  for i, report in self.reports {
    guard report is { "errors": Array(issues), "mismatches": Array(diffs), .. } else {
      abort("session report")
    }
    errors += issues.length()
    for d in diffs {
      guard d is { "path": String(path), "reason": String(reason), .. } else {
        abort("session mismatch")
      }
      let code = mismatch_code(path, reason)
      totals[code] = totals.get(code).unwrap_or(0) + 1
      count += 1
      if details.length() < limit {
        let selection = self.contract.explain_path(i, path)
        details.push({
          "interaction": i,
          "code": code,
          "path": path,
          "rule": selection,
        })
      }
    }
  }
  {
    "exit_code": self.exit_code(),
    "execution_errors": errors,
    "total": count,
    "omitted": count - details.length(),
    "counts": Json(totals),
    "details": Json(details),
  }
}
