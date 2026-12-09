///|
priv enum JsonMedia {
  JsonOnly
  JsonUtf8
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
        ["charset", "utf-8" | "\"utf-8\""] => Some(JsonUtf8)
        _ => None
      }
    }
    _ => None
  }
}

///|
fn compile_response_media(headers : Json?) -> JsonMedia? raise ContractError {
  guard headers is Some(headers) else { return None }
  guard headers is Object(fields) else {
    raise Invalid("response/headers: expected object")
  }
  let mut media = None
  for key, value in fields {
    if key.to_lower() != "content-type" {
      raise Invalid("response/headers/" + key + ": unsupported field")
    }
    if media is Some(_) {
      raise Invalid("response/headers: duplicate Content-Type")
    }
    let raw = match value {
      String(text) | [String(text)] => text
      _ =>
        raise Invalid("response/headers/Content-Type: expected a single value")
    }
    guard parse_json_media(raw) is Some(parsed) else {
      raise Invalid(
        "response/headers/Content-Type: expected application/json with optional UTF-8 charset",
      )
    }
    media = Some(parsed)
  }
  media
}

///|
fn matches_json_media(expected : JsonMedia, received : String) -> Bool {
  match (expected, parse_json_media(received)) {
    (JsonOnly, Some(_)) | (JsonUtf8, Some(JsonUtf8)) => true
    _ => false
  }
}
