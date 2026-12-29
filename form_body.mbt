///|
fn form_media(media : String) -> Bool {
  media == "application/x-www-form-urlencoded"
}

///|
fn hex_digit(byte : Int32) -> Int32? {
  if byte >= 48 && byte <= 57 {
    Some(byte - 48)
  } else if byte >= 65 && byte <= 70 {
    Some(byte - 55)
  } else if byte >= 97 && byte <= 102 {
    Some(byte - 87)
  } else {
    None
  }
}

///|
/// Decode one form name or value. A malformed escape stays literal. Bytes that
/// are not UTF-8 keep their escapes, so different bytes never compare equal.
fn form_text(raw : String) -> String {
  let source = @utf8.encode(raw)
  let bytes : Array[Byte] = []
  let mut i = 0
  while i < source.length() {
    let byte = source[i]
    i += 1
    if byte == b'+' {
      bytes.push(b' ')
    } else if byte == b'%' &&
      i + 1 < source.length() &&
      hex_digit(source[i].to_int()) is Some(high) &&
      hex_digit(source[i + 1].to_int()) is Some(low) {
      bytes.push((high * 16 + low).to_byte())
      i += 2
    } else {
      bytes.push(byte)
    }
  }
  @utf8.decode(Bytes::from_array(bytes)) catch {
    _ => raw
  }
}

///|
fn form_escape(text : String) -> String {
  let hex = "0123456789ABCDEF".to_array()
  let out = StringBuilder()
  for byte in @utf8.encode(text) {
    let n = byte.to_int()
    let c = n.unsafe_to_char()
    if c == ' ' {
      out.write_char('+')
    } else if (c >= 'a' && c <= 'z') ||
      (c >= 'A' && c <= 'Z') ||
      (c >= '0' && c <= '9') ||
      "*-._".contains(c.to_string()) {
      out.write_char(c)
    } else {
      out.write_char('%')
      out.write_char(hex[n / 16])
      out.write_char(hex[n % 16])
    }
  }
  out.to_string()
}

///|
/// Split a form into raw name and value tokens, skipping empty segments.
fn form_pairs(
  text : String,
  at : String,
) -> Array[(String, String)] raise ContractError {
  let pairs = []
  for part in text.split("&") {
    if part.is_empty() {
      continue
    }
    guard pairs.length() < 100000 else {
      raise Invalid(at + ": exceeds 100000 form fields")
    }
    let mut i = 0
    while i < part.length() && part.code_unit_at(i) != '=' {
      i += 1
    }
    pairs.push(
      (
        part[:i].to_owned(),
        if i < part.length() {
          part[i + 1:].to_owned()
        } else {
          ""
        },
      ),
    )
  }
  pairs
}

///|
fn form_fields(
  text : String,
  at : String,
) -> Map[String, Array[String]] raise ContractError {
  let fields : Map[String, Array[String]] = Map([])
  for pair in form_pairs(text, at) {
    let name = form_text(pair.0)
    if !fields.contains(name) {
      fields[name] = []
    }
    fields[name].push(form_text(pair.1))
  }
  fields
}

///|
/// Form values are text. Accept the spellings that the official verifier reads
/// as numbers, whose integer form is unsigned.
fn numeric_text(kind : String, text : String) -> Bool {
  if kind == "integer" {
    re"^[+]?[0-9]+$".execute(text) is Some(_)
  } else {
    re"^[+\-]?([0-9]+[.]?[0-9]*|[.][0-9]+)([eE][+\-]?[0-9]+)?$".execute(text)
    is Some(_)
  }
}

///|
/// Compare forms by field. Field order and equivalent escapes do not matter.
/// Repeated values keep their order, and their count is fixed unless a rule
/// other than equality covers the field.
fn match_form(
  expected : String,
  actual : String,
  raw : Map[String, Json],
  path : String,
  out : Array[Mismatch],
) -> Unit raise ContractError {
  let left = form_fields(expected, "/expected" + path)
  let right = form_fields(actual, "/actual" + path)
  let groups = compile_matchers(Json(left), raw, "/matchingRules/body").map(g => {
    ..g,
    rules: g.rules.map(r => if r is Numeric(k) { NumericText(k) } else { r }),
  })
  let index = rule_index(groups)
  let ctx : Comparison = {
    index,
    strict: true,
    out,
    steps: [],
    remaining: 100000,
  }
  for name, values in left {
    let at = path + "/" + pointer(name)
    guard right.get(name) is Some(found) else {
      out.push({ path: at, reason: "missing form field", })
      continue
    }
    ctx.steps.push(Field(name))
    let group = index.select(ctx.steps)
    let repeated = group is Some(g) && !g.rules.any(r => r is Equal)
    if repeated && group is Some(g) {
      let count = found.length()
      let fits = fn(rule : BodyRule) {
        match rule {
          Like(lo, hi) =>
            count >= lo.unwrap_or(0) && count <= hi.unwrap_or(1000000)
          _ => true
        }
      }
      if !(if g.any { g.rules.any(fits) } else { g.rules.all(fits) }) {
        out.push({ path: at, reason: "value count outside bounds", })
      }
    } else if found.length() != values.length() {
      out.push({ path: at, reason: "value count differs", })
    }
    for i, text in found {
      if i >= values.length() && !repeated {
        break
      }
      ctx.steps.push(Index(i))
      ctx.visit(
        Json(values.get(i).unwrap_or(values[0])),
        Json(text),
        at + "/\{i}",
      )
      ignore(ctx.steps.pop())
    }
    ignore(ctx.steps.pop())
  }
  for name in right.keys() {
    if !left.contains(name) {
      out.push({
        path: path + "/" + pointer(name),
        reason: "unexpected form field",
      })
    }
  }
}

///|
/// Replace the values that a field path selects, leaving other fields as
/// written. A bare field name selects its first value.
fn rewrite_form(
  text : String,
  steps : Array[Step],
  at : String,
  replace : (String) -> String raise ContractError,
) -> String raise ContractError {
  let (field, wanted) = match steps {
    [Field(k)] => (k, Some(0))
    [Field(k), Index(i)] => (k, Some(i))
    [Field(k), AnyIndex] => (k, None)
    _ => raise Invalid(at + ": expected a form field path")
  }
  let mut seen = 0
  let mut changed = false
  let parts = []
  for pair in form_pairs(text, at) {
    let (name, value) = pair
    let mut next = value
    if form_text(name) == field {
      if wanted is None || wanted == Some(seen) {
        next = form_escape(replace(form_text(value)))
        changed = true
      }
      seen += 1
    }
    parts.push(name + "=" + next)
  }
  guard changed else { raise Invalid(at + ": missing generator target") }
  parts.join("&")
}
