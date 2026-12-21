///|
fn form_boundary(media : String, at : String) -> Bytes raise ContractError {
  let params = media_parameters(media, at)
  guard (params[""] == "multipart/form-data" || params[""] == "multipart/mixed") &&
    params.get("boundary") is Some(b) &&
    b.length() >= 1 &&
    b.length() <= 70 &&
    !b.has_suffix(" ") &&
    b
    .to_array()
    .all(c => {
      (c >= 'a' && c <= 'z') ||
      (c >= 'A' && c <= 'Z') ||
      (c >= '0' && c <= '9') ||
      "'()+_,-./:=? ".contains(c.to_string())
    }) else {
    raise Invalid(at + ": invalid multipart boundary")
  }
  @utf8.encode("--" + b)
}

///|
fn delimiter(
  data : Bytes,
  marker : Bytes,
  start : Int32,
  at : String,
) -> Int32 raise ContractError {
  let mut i = start
  while i + marker.length() + 2 <= data.length() {
    if data[i] == 13 && data[i + 1] == 10 && data[i + 2:].has_prefix(marker) {
      let rest = data[i + 2 + marker.length():]
      if rest.has_prefix(b"\r\n") ||
        rest.has_prefix(b"--\r\n") ||
        rest == b"--"[:] {
        return i
      }
    }
    i += 1
  }
  raise Invalid(at + ": missing closing boundary after byte \{start}")
}

///|
fn form_headers(
  data : BytesView,
  at : String,
) -> Map[String, String] raise ContractError {
  let text = @utf8.decode(data) catch {
    _ => raise Invalid(at + ": invalid header encoding")
  }
  let fields = Map([])
  for line in text.split("\r\n") {
    let s = line.to_owned()
    let mut i = 0
    while i < s.length() && s.code_unit_at(i) != ':' {
      i += 1
    }
    guard i > 0 && i < s.length() else {
      raise Invalid(at + ": malformed part header")
    }
    let key = s[:i].to_owned().to_lower()
    guard re"^[a-z0-9\-]+$".execute(key) is Some(_) &&
      !fields.contains(key) &&
      !s.to_array().any(c => c < ' ' || c == '\u007f') else {
      raise Invalid(at + ": invalid or duplicate header " + key)
    }
    if key == "content-transfer-encoding" {
      raise Invalid(at + ": transfer encoding unsupported")
    }
    fields[key] = s[i + 1:].trim().to_owned()
  }
  fields
}

///|
/// Parse a bounded multipart/form-data body. Each key maps to an ordered list
/// of parts. File bytes are represented using canonical Base64.
pub fn form_data(media : String, data : Bytes) -> Json raise ContractError {
  guard media_name(media) == "multipart/form-data" else {
    raise Invalid("/body: expected multipart/form-data")
  }
  decode_form(media, data, 0, Ref(256), None, "/body")
}

///|
fn decode_form(
  media : String,
  data : Bytes,
  depth : Int32,
  budget : Ref[Int32],
  parent : String?,
  path : String,
) -> Json raise ContractError {
  guard depth < 8 else {
    raise Invalid(path + ": multipart nesting exceeds 8 levels")
  }
  guard data.length() <= 1000000 else { raise Invalid(path + ": exceeds 1 MB") }
  let marker = form_boundary(media, path + "/content-type")
  guard data.has_prefix(marker) else {
    raise Invalid(path + ": missing initial boundary")
  }
  let mut pos = marker.length()
  let fields : Map[String, Array[Json]] = Map([])
  let mut count = 0
  while true {
    if data[pos:].has_prefix(b"--") {
      guard count > 0 &&
        (
          pos + 2 == data.length() ||
          (pos + 4 == data.length() && data[pos + 2:].has_prefix(b"\r\n"))
        ) else {
        raise Invalid(path + ": empty form or trailing bytes")
      }
      break
    }
    let at = path + "/parts/\{count}"
    guard budget.val > 0 && data[pos:].has_prefix(b"\r\n") else {
      raise Invalid(at + ": expected CRLF and at most 256 parts")
    }
    budget.val -= 1
    pos += 2
    let limit = Int32::min(data.length(), pos + 8196)
    guard data[pos:limit].find(b"\r\n\r\n") is Some(n) else {
      raise Invalid(at + ": missing headers or headers exceed 8192 bytes")
    }
    let headers = form_headers(data[pos:pos + n], at)
    guard headers.get("content-disposition") is Some(disposition) else {
      raise Invalid(at + ": missing Content-Disposition")
    }
    let attrs = media_parameters(disposition, at)
    let kind = attrs[""]
    let field = match attrs.get("name") {
      None => parent
      n => n
    }
    guard (
        kind == "form-data" ||
        (parent is Some(_) && (kind == "attachment" || kind == "file"))
      ) &&
      field is Some(name) &&
      !name.is_empty() else {
      raise Invalid(at + ": expected form-data name")
    }
    headers.remove("content-disposition")
    if kind == "form-data" {
      attrs.remove("")
    }
    attrs.remove("name")
    pos += n + 4
    let end = delimiter(data, marker, pos, at)
    let raw = data[pos:end].to_owned()
    let t = headers.get("content-type").unwrap_or("text/plain")
    let nested = media_name(t).has_prefix("multipart/")
    let file = !nested &&
      (attrs.contains("filename") || binary_media(media_name(t)))
    let value = if nested {
      decode_form(t, raw, depth + 1, budget, Some(name), at + "/value")
    } else if file {
      Json(@base64.encode(raw))
    } else {
      decode_payload(raw, t, at)
    }
    if !fields.contains(name) {
      fields[name] = []
    }
    fields[name].push({
      "attributes": Json(attrs),
      "headers": Json(headers),
      "binary": file,
      "value": value,
    })
    count += 1
    pos = end + 2 + marker.length()
  }
  Json(fields)
}

///|
fn form_bytes(
  body : Json,
  media : String,
  path : String,
) -> Bytes raise ContractError {
  let data = if body is String(s) && s.has_prefix("--") {
    @utf8.encode(s)
  } else {
    decode_binary(body, path)
  }
  ignore(form_data(media, data))
  data
}
