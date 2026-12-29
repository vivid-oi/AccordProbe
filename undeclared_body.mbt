///|
/// Read a body whose part declares no Content-Type by its shape, as the official
/// verifier does. The result holds the media type and the example to compare.
fn infer_body(body : Json) -> (String, Json) {
  guard body is String(text) else { return ("application/json", body) }
  let head = text.trim().to_owned()
  let lower = head.to_lower()
  if lower.has_prefix("<!doctype html") || lower.has_prefix("<html") {
    return ("text/html", body)
  }
  if head.has_prefix("<") {
    ignore(xml_root(text, "")) catch {
      _ => return ("text/plain", body)
    }
    return ("application/xml", body)
  }
  let value = parse_json(text) catch { _ => return ("text/plain", body) }
  match value {
    Object(_) | Array(_) | String(_) => ("application/json", value)
    // "5" and "true" stay JSON strings rather than becoming a number or flag.
    _ => ("application/json", body)
  }
}

///|
fn same_media(inferred : String, received : String) -> Bool {
  match inferred {
    "application/json" => json_type(received)
    "application/xml" =>
      received == inferred ||
      received == "text/xml" ||
      received.has_suffix("+xml")
    _ => received == inferred
  }
}

///|
/// Text bodies travel as written. Values and JSON text are sent as JSON.
fn undeclared_payload(
  body : Json,
  headers : Map[String, String],
) -> Bytes? raise ContractError {
  if body is Null {
    return None
  }
  let (media, value) = infer_body(body)
  if media == "application/json" {
    headers["content-type"] = media
  }
  match body {
    String(text) if media != "application/json" || !(value is String(_)) =>
      Some(@utf8.encode(text))
    _ => Some(encode_payload(value, "application/json", "/request/body"))
  }
}
