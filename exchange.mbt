///|
/// Validated request for a single provider origin.
pub struct Exchange {
  verb : String
  target : String
  priv headers : Map[String, String]
  payload : Bytes?
  priv expected : Json
  priv empty_body : Bool
  priv inferred_media : String
}

///|
fn media_name(raw : String) -> String {
  raw.split(";").collect()[0].trim().to_owned().to_lower()
}

///|
fn expects_no_body(response : Map[String, Json]) -> Bool {
  response.get("body") is Some(Null | String(""))
}

///|
fn json_type(t : String) -> Bool {
  t == "" || t == "application/json" || t.has_suffix("+json")
}

///|
fn text_type(t : String) -> Bool {
  t.has_prefix("text/") ||
  t == "application/xml" ||
  t.has_suffix("+xml") ||
  t.has_suffix("+yaml") ||
  form_media(t) ||
  [
    "application/yaml", "application/x-yaml", "application/toml", "application/javascript",
    "application/x-javascript", "application/ecmascript", "application/sql", "application/csv",
    "application/x-ndjson", "application/jwt", "application/x-sh",
  ].contains(t)
}

///|
fn encode_payload(
  body : Json,
  media : String,
  path : String,
) -> Bytes raise ContractError {
  let t = media_name(media)
  if t == "multipart/form-data" {
    return form_bytes(body, media, path)
  }
  if binary_media(t) {
    return decode_binary(body, path)
  }
  if json_type(t) {
    return @utf8.encode(body.stringify())
  }
  if text_type(t) {
    guard body is String(s) else { raise Invalid(path + ": expected text") }
    return @utf8.encode(s)
  }
  raise Invalid(path + ": unsupported media type " + t)
}

///|
fn decode_payload(
  data : Bytes,
  media : String,
  path : String,
) -> Json raise ContractError {
  let t = media_name(media)
  if t == "multipart/form-data" {
    return Json(@base64.encode(data))
  }
  if binary_media(t) {
    return Json(@base64.encode(data))
  }
  let text = @utf8.decode(data) catch {
    _ => raise Invalid(path + ": invalid UTF-8")
  }
  if json_type(t) {
    return parse_json(text) catch {
      Invalid(s) => raise Invalid(path + ": " + s)
    }
  }
  if text_type(t) {
    return Json(text)
  }
  raise Invalid(path + ": unsupported media type " + t)
}

///|
fn wire_headers(
  request : Map[String, Json],
  lines : Array[(String, String)]?,
) -> Map[String, String] raise ContractError {
  let result = Map([])
  let fields = lower_keys(
    fields_of(request, "headers", "/request"),
    "/request/headers",
  )
  for key, value in fields {
    let at = "/request/headers/" + pointer(key)
    guard re"^[a-z0-9!#$%&'*+.^_|~\-]+$".execute(key) is Some(_) else {
      raise Invalid(at + ": invalid header name")
    }
    if [
        "host", "content-length", "transfer-encoding", "connection", "upgrade", "expect",
        "trailer", "proxy-authorization",
      ].contains(key) {
      raise Invalid(at + ": transport-managed header")
    }
    let values = string_list(value, at)
    if values.is_empty() ||
      values.any(s => s.to_array().any(c => c < ' ' || c > '~')) {
      raise Invalid(at + ": expected printable ASCII values")
    }
    if lines is Some(all) {
      if values.length() > 1 &&
        ["content-type", "authorization", "user-agent", "referer", "origin"].contains(
          key,
        ) {
        raise Invalid(at + ": repeated singleton")
      }
      for v in values {
        all.push((key, v))
      }
      if values.length() > 1 {
        continue
      }
    }
    if values.length() > 1 &&
      ![
        "accept", "accept-language", "accept-encoding", "cache-control", "cookie",
        "via", "link", "accept-charset", "content-encoding", "content-language",
        "allow", "if-match", "if-none-match",
      ].contains(key) {
      raise Invalid(at + ": cannot safely combine repeated lines")
    }
    result[key] = values.join(if key == "cookie" { "; " } else { ", " })
  }
  result
}

///|
/// Build one exchange from two Pact fragments. Use a new exchange per request.
pub fn prepare_exchange(
  request : String,
  response : String,
) -> Exchange raise ContractError {
  build_exchange(request, response, None)
}

///|
/// A caller-supplied transport must send each pair as a separate line.
pub struct LineExchange {
  verb : String
  target : String
  lines : Array[(String, String)]
  payload : Bytes?
  priv plan : Exchange
}

///|
pub fn prepare_lines(
  request : String,
  response : String,
) -> LineExchange raise ContractError {
  let lines = []
  let plan = build_exchange(request, response, Some(lines))
  if plan.headers.get("content-type") is Some(t) &&
    !lines.any(p => p.0 == "content-type") {
    lines.push(("content-type", t))
  }
  { verb: plan.verb, target: plan.target, lines, payload: plan.payload, plan, }
}

///|
fn build_exchange(
  request : String,
  response : String,
  lines : Array[(String, String)]?,
) -> Exchange raise ContractError {
  let raw = parse_json(request)
  let r = object(
    raw,
    ["method", "path", "headers", "query", "body", "matchingRules"],
    "/request",
  )
  drop_null(r, ["headers", "query", "matchingRules"])
  let verb = required_string(r, "method", "/request").to_upper()
  guard ["GET", "HEAD", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"].contains(
    verb,
  ) else {
    raise Invalid("/request/method: unsupported method")
  }
  let target = compile_target(r, "/request")
  guard target.length() <= 8192 else {
    raise Invalid("/request/path: exceeds 8192 units")
  }
  let headers = wire_headers(r, lines)
  let declared = headers.contains("content-type")
  if r.contains("matchingRules") {
    let example = r.copy()
    let mut assumed_media = ""
    if !declared && r.get("body") is Some(body) {
      let (media, value) = infer_body(body)
      assumed_media = media
      example["body"] = value
    }
    let literal = example.copy()
    literal.remove("matchingRules")
    ignore(compare_parts(Request, Json(example), Json(literal), assumed_media~))
  }
  let payload = match r.get("body") {
    Some(v) => {
      if verb == "HEAD" {
        raise Invalid("/request/body: HEAD cannot carry a payload")
      }
      let data = if declared {
        Some(encode_payload(v, headers["content-type"], "/request/body"))
      } else {
        undeclared_payload(v, headers)
      }
      if data is Some(bytes) && bytes.length() > 1000000 {
        raise Invalid("/request/body: exceeds 1 MB")
      }
      data
    }
    None => None
  }
  let expected = parse_json(response)
  let res = object(
    expected,
    ["status", "headers", "body", "matchingRules", "generators"],
    "/response",
  )
  drop_null(res, ["headers", "matchingRules", "generators"])
  // Response generators serve the consumer's mock server. Like the official
  // verifier, compare the provider with the recorded example instead.
  ignore(fields_of(res, "generators", "/response"))
  let status = req(res, "status", "/response")
  guard status is Number(n, ..) &&
    !is_decimal(status) &&
    n >= 100.0 &&
    n <= 599.0 else {
    raise Invalid("/response/status: expected 100..599")
  }
  // A null or empty example expects a response without body bytes.
  let empty_body = expects_no_body(res)
  if empty_body {
    res.remove("body")
    let rs = fields_of(res, "matchingRules", "/response")
    rs.remove("body")
    res["matchingRules"] = Json(rs)
  }
  let mut inferred_media = ""
  if res.get("body") is Some(body) && declared_media(res) is None {
    let (media, value) = infer_body(body)
    inferred_media = media
    res["body"] = value
  }
  if verb == "HEAD" && res.contains("body") {
    raise Invalid("/response/body: HEAD has no response body")
  }
  let sample = res.copy()
  sample.remove("matchingRules")
  sample.remove("generators")
  ignore(
    compare_parts(
      ResponsePart,
      Json(res),
      Json(sample),
      assumed_media=inferred_media,
    ),
  )
  {
    verb,
    target,
    headers,
    payload,
    expected: Json(res),
    empty_body,
    inferred_media,
  }
}

///|
fn declared_media(part : Map[String, Json]) -> String? raise ContractError {
  let fields = lower_keys(
    fields_of(part, "headers", "/response"),
    "/response/headers",
  )
  match fields.get("content-type") {
    Some(String(s) | [String(s)]) => Some(s)
    None => None
    _ =>
      raise Invalid(
        "/response/headers/content-type: expected single media type",
      )
  }
}

///|
/// Match the received status, headers and bytes without serializing the transport.
pub fn Exchange::check(
  self : Exchange,
  status : Int32,
  headers : Map[String, String],
  data : Bytes,
) -> Array[Mismatch] raise ContractError {
  self.check_fields(status, Json(headers), data)
}

///|
/// Preserve order within each case-insensitive response header.
pub fn LineExchange::check(
  self : LineExchange,
  status : Int32,
  lines : Array[(String, String)],
  data : Bytes,
) -> Array[Mismatch] raise ContractError {
  self.plan.check_lines(status, lines, data)
}

///|
/// Match a response from a client exposing repeated fields as separate pairs.
pub fn Exchange::check_lines(
  self : Exchange,
  status : Int32,
  lines : Array[(String, String)],
  data : Bytes,
) -> Array[Mismatch] raise ContractError {
  let fields : Map[String, Array[String]] = Map([])
  for i, p in lines {
    let key = p.0.to_lower()
    guard re"^[a-z0-9!#$%&'*+.^_|~\-]+$".execute(key) is Some(_) &&
      !p.1.to_array().any(c => (c < ' ' && c != '\t') || c == '\u007f') else {
      raise Invalid("/response/headers/\{i}: invalid field line")
    }
    if !fields.contains(key) {
      fields[key] = []
    }
    if key == "content-type" && !fields[key].is_empty() {
      raise Invalid("/response/headers/\{i}: duplicate Content-Type")
    }
    fields[key].push(p.1)
  }
  self.check_fields(status, Json(fields), data)
}

///|
/// Report a body that cannot be compared: absent, or of another media type than
/// the example suggests when the contract declares none.
fn Exchange::body_problem(
  self : Exchange,
  media : String,
  actual : Map[String, Json],
  data : Bytes,
) -> String? raise ContractError {
  let name = media_name(media)
  if data.is_empty() {
    return if json_type(name) {
      Some("missing JSON body")
    } else if text_type(name) && !name.contains("xml") && !form_media(name) {
      Some("missing text body")
    } else {
      None
    }
  }
  if self.inferred_media.is_empty() {
    return None
  }
  let received = match declared_media(actual) {
    Some(text) => media_name(text)
    None => {
      let text = @utf8.decode(data) catch {
        _ => raise Invalid("/body: invalid UTF-8")
      }
      infer_body(Json(text)).0
    }
  }
  if same_media(self.inferred_media, received) {
    None
  } else {
    Some("expected \{self.inferred_media} content, received \{received}")
  }
}

///|
fn Exchange::check_fields(
  self : Exchange,
  status : Int32,
  headers : Json,
  data : Bytes,
) -> Array[Mismatch] raise ContractError {
  guard self.expected is Object(res) else { abort("compiled response") }
  if data.length() > 1000000 {
    raise Invalid("/body: exceeds 1 MB")
  }
  let actual : Map[String, Json] = {
    "status": Json(status),
    "headers": headers,
  }
  if res.get("body") is Some(_) {
    let media = declared_media(res).unwrap_or(self.inferred_media)
    if self.body_problem(media, actual, data) is Some(reason) {
      let copy = res.copy()
      copy.remove("body")
      let rs = fields_of(res, "matchingRules", "/response").copy()
      rs.remove("body")
      copy["matchingRules"] = Json(rs)
      let errors = compare_parts(ResponsePart, Json(copy), Json(actual))
      errors.push({ path: "/body", reason, })
      return errors
    }
    actual["body"] = decode_payload(data, media, "/body")
  }
  let errors = compare_parts(
    ResponsePart,
    self.expected,
    Json(actual),
    assumed_media=self.inferred_media,
  )
  if self.empty_body && !data.is_empty() {
    errors.push({ path: "/body", reason: "expected an empty body", })
  }
  errors
}

///|
pub fn Exchange::request_headers(self : Exchange) -> Map[String, String] {
  self.headers.copy()
}
