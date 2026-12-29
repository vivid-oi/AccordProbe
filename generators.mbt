///|
pub(all) enum Mode {
  Consumer
  Provider
}

///|
struct Generation {
  rng : @random.Rand
  mode : Mode
  now : String
  state : Map[String, Json]
}

///|
/// Create a reproducible generation stream. A 32-byte seed is required.
pub fn Generation::new(
  mode : Mode,
  seed : Bytes,
  now~ : String = "",
  context~ : String = "{}",
) -> Generation raise ContractError {
  guard seed.length() == 32 else { raise Invalid("seed: expected 32 bytes") }
  guard parse_json(context) is Object(state) else {
    raise Invalid("context: expected object")
  }
  { rng: @random.Rand::chacha8(seed~), mode, now, state, }
}

///|
fn gen_int(
  m : Map[String, Json],
  k : String,
  default_value : Int32,
  at : String,
) -> Int32 raise ContractError {
  match m.get(k) {
    None => default_value
    Some(Number(n, ..) as value) if !is_decimal(value) &&
      n >= -2147483648.0 &&
      n <= 2147483647.0 => n.to_int()
    _ => raise Invalid(at + "/" + k + ": expected signed 32-bit integer")
  }
}

///|
fn random_text(rng : @random.Rand, alphabet : String, n : Int32) -> String {
  let chars = alphabet.to_array()
  String::from_array(Array::makei(n, _ => chars[rng.int(limit=chars.length())]))
}

///|
fn state_value(
  expr : String,
  state : Map[String, Json],
  at : String,
) -> Json raise ContractError {
  if !expr.contains("\u0024{") {
    guard state.get(expr) is Some(v) else {
      raise Invalid(at + ": missing provider state key " + expr)
    }
    return v
  }
  let mut i = 0
  let mut out = ""
  while i < expr.length() {
    if expr.code_unit_at(i) == '$' &&
      i + 1 < expr.length() &&
      expr.code_unit_at(i + 1) == '{' {
      let start = i + 2
      i = start
      while i < expr.length() && expr.code_unit_at(i) != '}' {
        i += 1
      }
      guard i < expr.length() else {
        raise Invalid(at + ": unclosed state expression")
      }
      let key = expr[start:i].to_owned()
      guard state.get(key) is Some(value) else {
        raise Invalid(at + ": missing provider state key " + key)
      }
      if start == 2 && i + 1 == expr.length() {
        return value
      }
      out += scalar_text(value)
    } else {
      out += expr[i:i + 1].to_owned()
    }
    if out.length() > 65536 {
      raise Invalid(at + ": interpolated text too large")
    }
    i += 1
  }
  Json(out)
}

///|
fn Generation::value(
  self : Generation,
  raw : Json,
  old : Json,
  at : String,
) -> Json raise ContractError {
  guard raw is Object(m) else {
    raise Invalid(at + ": expected generator object")
  }
  let kind = required_string(m, "type", at)
  let rng = self.rng
  let hex = "0123456789abcdef"
  match kind {
    "RandomInt" => {
      ignore(object(raw, ["type", "min", "max"], at))
      let lo = gen_int(m, "min", 0, at).to_int64()
      let hi = gen_int(m, "max", 2147483647, at).to_int64()
      guard hi >= lo else { raise Invalid(at + "/max: below min") }
      let number = lo + rng.int64(limit=hi - lo + 1L)
      Json(number.to_int())
    }
    "RandomString" | "RandomHexadecimal" | "RandomDecimal" => {
      let k = if kind == "RandomString" { "size" } else { "digits" }
      ignore(object(raw, ["type", k], at))
      let n = gen_int(m, k, 10, at)
      guard n > 0 && n <= 4096 else {
        raise Invalid(at + "/" + k + ": expected 1..4096")
      }
      if kind == "RandomDecimal" {
        guard n >= 2 && n <= 127 else {
          raise Invalid(at + "/digits: decimal requires 2..127 digits")
        }
        parse_json(
          random_text(rng, "123456789", 1) +
          "." +
          random_text(rng, "0123456789", n - 1),
        )
      } else {
        Json(
          random_text(
            rng,
            if k == "size" {
              "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
            } else {
              hex
            },
            n,
          ),
        )
      }
    }
    "RandomBoolean" => {
      ignore(object(raw, ["type"], at))
      Json(rng.boolean())
    }
    "Regex" => {
      ignore(object(raw, ["type", "regex"], at))
      Json(generate_regex(required_string(m, "regex", at), rng, at + "/regex"))
    }
    "Uuid" => {
      ignore(object(raw, ["type", "format"], at))
      let raw = random_text(rng, hex, 12) +
        "4" +
        random_text(rng, hex, 3) +
        random_text(rng, "89ab", 1) +
        random_text(rng, hex, 15)
      let hyphens = raw[:8].to_owned() +
        "-" +
        raw[8:12].to_owned() +
        "-" +
        raw[12:16].to_owned() +
        "-" +
        raw[16:20].to_owned() +
        "-" +
        raw[20:].to_owned()
      match m.get("format") {
        None | Some(String("simple")) => Json(raw)
        Some(String("lower-case-hyphenated" | "hyphenated")) => Json(hyphens)
        Some(String("upper-case-hyphenated")) => Json(hyphens.to_upper())
        Some(String("urn")) => Json("urn:uuid:" + hyphens)
        _ => raise Invalid(at + "/format: unsupported UUID format")
      }
    }
    "Date" | "Time" | "DateTime" => {
      ignore(object(raw, ["type", "format", "expression"], at))
      let format = if m.contains("format") {
        required_string(m, "format", at)
      } else {
        match kind {
          "Date" => "yyyy-MM-dd"
          "Time" => "HH:mm:ss"
          _ => "yyyy-MM-dd'T'HH:mm:ssXXX"
        }
      }
      let expr = if m.contains("expression") {
        required_string(m, "expression", at)
      } else {
        ""
      }
      Json(calendar(relative_clock(self.now, expr, at), format, at + "/format"))
    }
    "ProviderState" => {
      ignore(object(raw, ["type", "expression", "dataType"], at))
      let expr = required_string(m, "expression", at)
      if self.mode is Consumer {
        return old
      }
      let v = state_value(expr, self.state, at + "/expression")
      let t = m.get("dataType").unwrap_or(Json("RAW"))
      if t is String("RAW") {
        return v
      }
      if t is String("STRING") {
        return Json(scalar_text(v))
      }
      let parsed = parse_json(scalar_text(v)) catch {
        _ => raise Invalid(at + "/dataType: conversion failed")
      }
      match (t, parsed) {
        (String("BOOLEAN"), True | False)
        | (String("DECIMAL" | "NUMBER"), Number(_)) => parsed
        (String("INTEGER"), Number(_)) if !is_decimal(parsed) => parsed
        _ => raise Invalid(at + "/dataType: invalid conversion")
      }
    }
    "MockServerURL" => {
      ignore(object(raw, ["type", "regex", "example"], at))
      let sample = required_string(m, "example", at)
      let r = compile_pact_regex(required_string(m, "regex", at), at + "/regex")
      if self.mode is Provider {
        return old
      }
      guard self.state.get("mockServer") is Some({ "url": String(url), .. }) &&
        r.execute(sample) is Some(found) &&
        found.group(1) is Some(suffix) else {
        raise Invalid(at + ": expected mockServer.url and a captured suffix")
      }
      Json(url + suffix.to_owned())
    }
    _ => raise Invalid(at + "/type: unsupported generator " + kind)
  }
}

///|
fn Generation::rewrite(
  self : Generation,
  v : Json,
  steps : Array[Step],
  i : Int32,
  rule : Json,
  at : String,
  budget : Ref[Int32],
) -> Json raise ContractError {
  if i == steps.length() {
    let generated = self.value(rule, v, at)
    budget.val -= generated.stringify().length() + 1
    guard budget.val >= 0 else {
      raise Invalid(at + ": generation exceeds 1M units")
    }
    return generated
  }
  match (v, steps[i]) {
    (Object(m), Field(k)) if m.get(k) is Some(x) =>
      m[k] = self.rewrite(x, steps, i + 1, rule, at, budget)
    (Array(a), Index(j)) if a.get(j) is Some(x) =>
      a[j] = self.rewrite(x, steps, i + 1, rule, at, budget)
    (Array(a), AnyIndex) if !a.is_empty() =>
      for j, x in a {
        a[j] = self.rewrite(x, steps, i + 1, rule, at, budget)
      }
    (Object(m), AnyField) if !m.is_empty() =>
      for key in m.keys().collect() {
        m[key] = self.rewrite(m[key], steps, i + 1, rule, at, budget)
      }
    _ => raise Invalid(at + ": missing generator target")
  }
  v
}

///|
fn form_part(kind : Part, part : Map[String, Json]) -> Bool raise ContractError {
  let media = if kind is Message {
    metadata_of(part, "").get("contentType")
  } else {
    lower_keys(fields_of(part, "headers", ""), "/headers").get("content-type")
  }
  media is Some(String(text) | [String(text)]) && form_media(media_name(text))
}

///|
/// Materialize a Pact part. Only the executed generators field is removed.
pub fn Generation::generate(
  self : Generation,
  kind : Part,
  source : String,
) -> String raise ContractError {
  guard parse_json(source) is Object(m) else {
    raise Invalid("expected Pact part")
  }
  let cats = match kind {
    Request => ["path", "header", "query", "body"]
    ResponsePart => ["status", "header", "body"]
    Message => ["metadata", "body"]
  }
  let generators = object(
    m.get("generators").unwrap_or(Json::empty_object()),
    cats,
    "/generators",
  )
  let budget = Ref(1000000)
  for cat, raw in generators {
    let base = "/generators/" + cat
    if cat == "status" || cat == "path" {
      let result = self.value(raw, req(m, cat, ""), base)
      if cat == "status" {
        guard result is Number(n, ..) &&
          !is_decimal(result) &&
          n >= 100.0 &&
          n <= 599.0 else {
          raise Invalid(base + ": invalid generated status")
        }
        m[cat] = result
      } else {
        m[cat] = Json(scalar_text(result))
      }
      continue
    }
    guard raw is Object(rules) && rules.length() <= 256 else {
      raise Invalid(base + ": expected up to 256 generators")
    }
    let field = match cat {
      "body" if kind is Message => "contents"
      "metadata" if m.contains("metaData") => "metaData"
      "header" => "headers"
      _ => cat
    }
    let seen : Map[Array[Step], String] = Map([])
    for key, rule in rules {
      let at = base + "/" + pointer(key)
      let target = req(m, field, "")
      if cat == "body" {
        let path = if re"^[a-zA-Z0-9]".execute(key) is Some(_) {
          "$." + key
        } else {
          key
        }
        let steps = parse_path(path, at)
        if seen.get(steps) is Some(first) {
          raise Invalid(
            at + ": duplicate generator target, first seen at " + first,
          )
        }
        seen[steps] = at
        if !steps.is_empty() && target is String(text) && form_part(kind, m) {
          m[field] = Json(
            rewrite_form(text, steps, at, old => {
              scalar_text(self.rewrite(Json(old), [], 0, rule, at, budget))
            }),
          )
          continue
        }
        m[field] = self.rewrite(target, steps, 0, rule, at, budget)
      } else {
        guard target is Object(values) && values.get(key) is Some(old) else {
          raise Invalid(at + ": missing target")
        }
        if cat == "metadata" {
          values[key] = self.value(rule, old, at)
        } else if old is Array(items) && !items.is_empty() {
          for i, v in items {
            items[i] = Json(
              scalar_text(self.rewrite(v, [], 0, rule, at, budget)),
            )
          }
        } else if old is String(_) {
          values[key] = Json(scalar_text(self.value(rule, old, at)))
        } else {
          raise Invalid(at + ": expected string or non-empty list")
        }
      }
    }
  }
  m.remove("generators")
  let result = Json(m).stringify()
  ignore(parse_json(result))
  result
}
