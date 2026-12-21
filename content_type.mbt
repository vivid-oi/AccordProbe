///|
priv enum JsonMedia {
  JsonOnly
  JsonUtf8(String)
}

///|
// Restricted to ASCII HTTP field values and the single parameter we can honor.
fn parse_json_media(value : String) -> JsonMedia? {
  if value.length() > 256 ||
    value.to_array().any(c => (c < ' ' && c != '\t') || c > '~') {
    return None
  }
  let parts = value
    .to_lower()
    .split(";")
    .map(part => part.trim().to_owned())
    .collect()
  match parts {
    ["application/json"] => Some(JsonOnly)
    ["application/json", parameter] => {
      let assignment = parameter
        .split("=")
        .map(part => part.trim().to_owned())
        .collect()
      match assignment {
        ["charset", "utf-8" | "\"utf-8\""] => {
          let raw = value.split(";").collect()[1].split("=").collect()[0]
            .trim()
            .to_owned()
          Some(JsonUtf8(raw))
        }
        _ => None
      }
    }
    _ => None
  }
}

///|
fn content_type_header(
  headers : Json?,
  path : String,
) -> (String, String)? raise ContractError {
  guard headers is Some(headers) else { return None }
  guard headers is Object(fields) else {
    raise Invalid(path + ": expected object")
  }
  let mut raw = None
  for key, value in fields {
    let field = path + "/" + pointer(key)
    if key.to_lower() != "content-type" {
      raise Invalid(field + ": unsupported header")
    }
    if raw is Some(_) {
      raise Invalid(field + ": duplicate Content-Type")
    }
    raw = match value {
      String(text) | [String(text)] => Some((field, text))
      _ => raise Invalid(field + ": expected a single string value")
    }
  }
  raw
}

///|
fn compile_response_media(
  headers : Json?,
  path : String,
) -> JsonMedia? raise ContractError {
  guard content_type_header(headers, path) is Some((field, raw)) else {
    return None
  }
  guard parse_json_media(raw) is Some(parsed) else {
    raise Invalid(
      field + ": expected application/json with optional UTF-8 charset",
    )
  }
  Some(parsed)
}

///|
fn matches_json_media(expected : JsonMedia, received : String) -> Bool {
  match (expected, parse_json_media(received)) {
    (JsonOnly, Some(_)) => true
    (JsonUtf8(a), Some(JsonUtf8(b))) => a == b
    _ => false
  }
}
