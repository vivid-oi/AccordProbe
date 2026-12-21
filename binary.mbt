///|
fn binary_media(media : String) -> Bool {
  match media {
    "application/octet-stream"
    | "application/pdf"
    | "application/zip"
    | "application/gzip"
    | "application/cbor"
    | "application/x-protobuf"
    | "application/protobuf"
    | "application/zstd"
    | "application/x-xz"
    | "application/wasm" => true
    _ =>
      (media.has_prefix("image/") && !media.has_suffix("+xml")) ||
      media.has_prefix("audio/") ||
      media.has_prefix("video/") ||
      media.has_prefix("font/")
  }
}

///|
fn decode_binary(value : Json, path : String) -> Bytes raise ContractError {
  guard value is String(s) else {
    raise Invalid(path + ": expected Base64 string")
  }
  guard s.length() % 4 == 0 && s.length() <= 1000000 else {
    raise Invalid(path + ": expected padded Base64 within 1M units")
  }
  let data = @base64.decode(s, ignore_whitespace=false) catch {
    _ => raise Invalid(path + ": malformed Base64")
  }
  if @base64.encode(data) != s {
    raise Invalid(path + ": noncanonical Base64 or nonzero padding bits")
  }
  data
}

///|
fn signature_type(data : Bytes) -> String? {
  if data.has_prefix(b"\x89PNG\r\n\x1a\n") {
    return Some("image/png")
  }
  if data.has_prefix(b"\xff\xd8\xff") {
    return Some("image/jpeg")
  }
  if data.has_prefix(b"GIF87a") || data.has_prefix(b"GIF89a") {
    return Some("image/gif")
  }
  if data.has_prefix(b"\x28\xb5\x2f\xfd") {
    return Some("application/zstd")
  }
  if data.has_prefix(b"\xfd7zXZ\x00") {
    return Some("application/x-xz")
  }
  if data.has_prefix(b"fLaC") {
    return Some("audio/flac")
  }
  if data.has_prefix(b"wOFF") {
    return Some("font/woff")
  }
  if data.has_prefix(b"wOF2") {
    return Some("font/woff2")
  }
  if data.has_prefix(b"%PDF-") {
    return Some("application/pdf")
  }
  if data.has_prefix(b"PK\x03\x04") ||
    data.has_prefix(b"PK\x05\x06") ||
    data.has_prefix(b"PK\x07\x08") {
    return Some("application/zip")
  }
  if data.has_prefix(b"\x1f\x8b\x08") {
    return Some("application/gzip")
  }
  if data.has_prefix(b"\x00asm\x01\x00\x00\x00") {
    return Some("application/wasm")
  }
  if data.length() >= 12 && data.has_prefix(b"RIFF") {
    if data[8:].has_prefix(b"WEBP") {
      return Some("image/webp")
    }
    if data[8:].has_prefix(b"WAVE") {
      return Some("audio/wav")
    }
  }
  None
}

///|
fn checked_type(value : String, at : String) -> String raise ContractError {
  let media = value.trim().to_owned().to_lower()
  match media {
    "image/png"
    | "image/jpeg"
    | "image/gif"
    | "image/webp"
    | "application/zstd"
    | "application/x-xz"
    | "audio/flac"
    | "font/woff"
    | "font/woff2"
    | "audio/wav"
    | "application/pdf"
    | "application/zip"
    | "application/gzip"
    | "application/wasm"
    | "application/json"
    | "text/plain"
    | "application/octet-stream" => media
    _ => raise Invalid(at + ": unsupported content type " + media)
  }
}

///|
fn matches_bytes(media : String, data : Bytes) -> Bool {
  match media {
    "application/octet-stream" => true
    "text/plain" | "application/json" => {
      let text = @utf8.decode(data) catch { _ => return false }
      if media == "text/plain" {
        return !text.contains("\u0000") && signature_type(data) is None
      }
      try {
        ignore(parse_json(text))
        true
      } catch {
        _ => false
      }
    }
    _ => signature_type(data) == Some(media)
  }
}

///|
fn byte_difference(expected : Bytes, actual : Bytes) -> String? {
  for i in 0..<Int32::min(expected.length(), actual.length()) {
    if expected[i] != actual[i] {
      return Some("binary content differs at byte \{i}")
    }
  }
  if expected.length() != actual.length() {
    return Some(
      "expected \{expected.length()} bytes, received \{actual.length()}",
    )
  }
  None
}

///|
/// Compare bytes literally, or check the actual signature for a contentType rule.
/// Signature recognition does not validate a complete file.
///
/// Example: match_binary(b"abc", b"abd") reports the offset 2.
pub fn match_binary(
  expected : Bytes,
  actual : Bytes,
  content_type? : String,
) -> Array[Mismatch] raise ContractError {
  guard expected.length() <= 1000000 && actual.length() <= 1000000 else {
    raise Invalid("/body: binary input exceeds 1M bytes")
  }
  if content_type is Some(t) {
    let media = checked_type(t, "/contentType")
    if !matches_bytes(media, actual) {
      return [
        { path: "/body", reason: "expected binary content type " + media, },
      ]
    }
  } else if byte_difference(expected, actual) is Some(reason) {
    return [{ path: "/body", reason, }]
  }
  []
}

///|
fn binary_part(
  expected : Json,
  actual : Json?,
  rules : Map[String, Json],
  path : String,
  out : Array[Mismatch],
) -> Unit raise ContractError {
  let example = decode_binary(expected, "/expected" + path)
  let at = "/matchingRules/body/$"
  let types : Array[String?] = []
  let mut any = false
  if rules.is_empty() {
    types.push(None)
  } else {
    guard rules.length() == 1 && rules.get("$") is Some(raw) else {
      raise Invalid("/matchingRules/body: binary rules require $")
    }
    let group = object(raw, ["matchers", "combine"], at)
    any = match group.get("combine") {
      None | Some(String("AND")) => false
      Some(String("OR")) => true
      _ => raise Invalid(at + "/combine: expected AND or OR")
    }
    guard req(group, "matchers", at) is Array(items) &&
      items.length() > 0 &&
      items.length() <= 32 else {
      raise Invalid(at + "/matchers: expected 1..32 matchers")
    }
    for i, r in items {
      let p = at + "/matchers/\{i}"
      match r {
        { "match": "equality", .. } => {
          ignore(object(r, ["match"], p))
          types.push(None)
        }
        { "match": "contentType", .. } => {
          let fields = object(r, ["match", "value"], p)
          types.push(
            Some(
              checked_type(required_string(fields, "value", p), p + "/value"),
            ),
          )
        }
        _ => raise Invalid(p + ": expected contentType or equality")
      }
    }
  }
  guard actual is Some(v) else {
    out.push({ path, reason: "missing binary body", })
    return
  }
  let bytes = decode_binary(v, "/actual" + path)
  let failures = []
  for t in types {
    let result = match_binary(example, bytes, content_type?=t)
    if result.is_empty() && any {
      return
    }
    for d in result {
      failures.push(d.reason)
    }
  }
  if !failures.is_empty() {
    out.push({ path, reason: failures.join(", "), })
  }
}
