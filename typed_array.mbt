///|
fn scalar_text(v : Json) -> String {
  match v {
    String(s) => s
    _ => v.stringify()
  }
}

///|
fn test_rule(
  rule : BodyRule,
  expected : Json,
  actual : Json,
  direct : Bool,
  path : String,
) -> String? raise ContractError {
  match rule {
    Like(lo, hi) =>
      match (expected, actual) {
        (Array(_), Array(items)) => {
          if direct && lo is Some(n) && items.length() < n {
            return Some("array length below minimum \{n}")
          }
          if direct && hi is Some(n) && items.length() > n {
            return Some("array length exceeds maximum \{n}")
          }
        }
        (String(_), String(_))
        | (True | False, True | False)
        | (Number(_), Number(_))
        | (Object(_), Object(_))
        | (Null, Null) => ()
        _ => return Some("type differs")
      }
    MapValues | Equal =>
      match (expected, actual) {
        (Number(_, repr=Some(a)), Number(_, repr=Some(b))) =>
          if !equal_numeric_literals(a, b) {
            return Some("numeric value or type differs")
          }
        (Object(_), Object(_)) | (Array(_), Array(_)) => ()
        _ => if expected != actual { return Some("value differs") }
      }
    RegexText(regex) => {
      let text = scalar_text(actual)
      if text.length() > 65536 {
        raise Invalid(path + ": regex input exceeds 65536 code units")
      }
      // Pact accepts a value only when the pattern covers all of it.
      let matched = regex.full(text, limit=1000000) catch {
        _ =>
          raise Invalid(path + ": regex execution refused or exceeded budget")
      }
      if matched is None {
        return Some("string does not match regex")
      }
    }
    Calendar(tokens) =>
      if !(actual is String(s) && valid_calendar(tokens, s)) {
        return Some("invalid calendar value or format")
      }
    Content(media) =>
      if actual is Object(_) ||
        !matches_bytes(media, @utf8.encode(scalar_text(actual))) {
        return Some("expected content type " + media)
      }
    Includes(s) =>
      if !scalar_text(actual).contains(s) {
        return Some("missing substring")
      }
    Numeric(kind) =>
      if !(actual is Number(_)) ||
        (kind == "integer" && is_decimal(actual)) ||
        (kind == "decimal" && !is_decimal(actual)) {
        return Some("expected JSON " + kind)
      }
    NumericText(kind) =>
      if !(actual is String(text) && numeric_text(kind, text)) {
        return Some("expected " + kind + " text")
      }
    BooleanValue =>
      if !(actual is (True | False | String("true") | String("false"))) {
        return Some("expected boolean")
      }
    NullValue => if !(actual is Null) { return Some("expected null") }
  }
  None
}

///|
priv struct Comparison {
  index : RuleIndex
  strict : Bool
  out : Array[Mismatch]
  steps : Array[Step]
  mut remaining : Int32
}

///|
fn compare(
  expected : Json,
  actual : Json,
  path : String,
  groups : Array[Group],
  out : Array[Mismatch],
  strict~ : Bool = false,
) -> Unit raise ContractError {
  compare_indexed(expected, actual, path, rule_index(groups), out, strict~)
}

///|
fn compare_indexed(
  expected : Json,
  actual : Json,
  path : String,
  index : RuleIndex,
  out : Array[Mismatch],
  strict~ : Bool = false,
) -> Unit raise ContractError {
  let ctx : Comparison = { index, strict, out, steps: [], remaining: 100000, }
  ctx.visit(expected, actual, path)
}

///|
/// List every difference between two containers without applying rules.
fn exact_differences(
  expected : Json,
  actual : Json,
  path : String,
) -> Array[Mismatch] raise ContractError {
  let out = []
  compare(expected, actual, path, [], out, strict=true)
  out
}

///|
fn Comparison::visit(
  self : Comparison,
  expected : Json,
  actual : Json,
  path : String,
) -> Unit raise ContractError {
  self.remaining -= 1
  if self.remaining < 0 {
    raise Invalid(path + ": exceeds 100000 comparisons")
  }
  let group = self.index.select(self.steps)
  let mut repeated = false
  let mut values = false
  if group is Some(g) {
    // Equality covers the whole value, so nested rules cannot relax it.
    let exact = if g.rules.any(r => r is Equal) &&
      (expected, actual) is ((Object(_), Object(_)) | (Array(_), Array(_))) {
      Some(exact_differences(expected, actual, path))
    } else {
      None
    }
    if exact is Some([]) && g.any {
      return
    }
    let mut failure = None
    for rule in g.rules {
      if rule is Equal && exact is Some([_, ..]) && g.any {
        if failure is None {
          failure = Some("value differs")
        }
        continue
      }
      let result = test_rule(
        rule,
        expected,
        actual,
        g.steps.length() == self.steps.length(),
        path,
      )
      if rule is MapValues &&
        g.steps.length() == self.steps.length() &&
        result is None {
        values = true
      }
      if rule is Like(_, _) && (!g.any || result is None) {
        repeated = true
      }
      if g.any && result is None {
        failure = None
        break
      }
      if result is Some(_) && failure is None {
        failure = result
      }
    }
    if failure is Some(reason) {
      self.out.push({
        path,
        reason: if g.any {
          "no OR alternative matched: " + reason
        } else {
          reason
        },
      })
    }
    if exact is Some(differences) && !g.any {
      self.out.append(differences)
      return
    }
  } else if test_rule(Equal, expected, actual, true, path) is Some(reason) {
    self.out.push({ path, reason, })
    return
  }
  match (expected, actual) {
    (Object(e), Object(a)) => {
      if values {
        if e.is_empty() {
          return
        }
        let examples = e.keys().collect()
        examples.sort_by((x, y) => x.lexical_compare(y))
        let names = a.keys().collect()
        guard names.length() <= self.remaining else {
          raise Invalid(path + ": exceeds field comparison budget")
        }
        names.sort_by((x, y) => x.lexical_compare(y))
        for k in names {
          self.steps.push(Field(k))
          self.visit(
            e.get(k).unwrap_or(e[examples[0]]),
            a[k],
            path + "/" + pointer(k),
          )
          ignore(self.steps.pop())
        }
        return
      }
      // Responses may carry extra fields, so an empty example accepts any object.
      if e.is_empty() && !a.is_empty() && self.strict && !repeated {
        self.out.push({ path, reason: "expected empty object", })
      }
      let keys = e.keys().collect()
      keys.sort_by((x, y) => x.lexical_compare(y))
      if keys.length() > self.remaining {
        raise Invalid(path + ": exceeds field comparison budget")
      }
      for key in keys {
        let next = path + "/" + pointer(key)
        match a.get(key) {
          None => {
            self.remaining -= 1
            self.out.push({
              path: next,
              reason: "required example field missing",
            })
          }
          Some(v) => {
            self.steps.push(Field(key))
            self.visit(e[key], v, next)
            ignore(self.steps.pop())
          }
        }
      }
      if !e.is_empty() && (self.strict || !self.index.groups.is_empty()) {
        let extras = a.keys().filter(k => !e.contains(k)).collect()
        extras.sort_by((x, y) => x.lexical_compare(y))
        for k in extras {
          self.steps.push(Field(k))
          let next = path + "/" + pointer(k)
          if self.index.select(self.steps) is Some(g) &&
            g.steps.length() == self.steps.length() &&
            g.steps.last() is Some(AnyField) {
            self.visit(e[keys[0]], a[k], next)
          } else if self.strict {
            self.out.push({ path: next, reason: "unexpected field", })
          }
          ignore(self.steps.pop())
        }
      }
    }
    (Array(e), Array(a)) => {
      if !repeated && e.length() != a.length() {
        self.out.push({ path, reason: "array length differs", })
      }
      if e.is_empty() {
        return
      }
      for j, v in a {
        if j >= e.length() && !repeated {
          break
        }
        self.steps.push(Index(j))
        self.visit(e.get(j).unwrap_or(e[0]), v, path + "/" + j.to_string())
        ignore(self.steps.pop())
      }
    }
    _ => ()
  }
}
