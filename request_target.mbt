///|
fn percent_encode(
  value : String,
  keep~ : String = "-._~",
) -> String raise ContractError {
  if value.length() > 8192 {
    raise Invalid("URL component exceeds target budget")
  }
  let bytes = @utf8.encode(value)
  // Refuse lossy encoding of any ill-formed UTF-16 input.
  let decoded = @utf8.decode(bytes, ignore_bom=false) catch {
    _ => raise Invalid("invalid URL Unicode")
  }
  if decoded != value {
    raise Invalid("URL Unicode cannot be encoded losslessly")
  }
  let hex = "0123456789ABCDEF"
  let out = StringBuilder()
  let mut length = 0
  for byte in bytes {
    let n = byte.to_int()
    if (n >= 65 && n <= 90) ||
      (n >= 97 && n <= 122) ||
      (n >= 48 && n <= 57) ||
      keep.contains_char(n.unsafe_to_char()) {
      out.write_char(n.unsafe_to_char())
      length += 1
    } else {
      out.write_string(
        "%" +
        hex[n / 16:n / 16 + 1].to_owned() +
        hex[n % 16:n % 16 + 1].to_owned(),
      )
      length += 3
    }
    if length > 8192 {
      raise Invalid("encoded URL component exceeds target budget")
    }
  }
  out.to_string()
}

///|
fn compile_target(
  request : Map[String, Json],
  base : String,
) -> String raise ContractError {
  let path = required_string(request, "path", base)
  if !path.has_prefix("/") ||
    path.has_prefix("//") ||
    path.contains("?") ||
    path.contains("#") ||
    path.to_array().any(c => c < ' ' || c == '\u007f' || c == '\\') {
    raise Invalid(
      base +
      "/path: expected origin-relative path without query/fragment/control characters",
    )
  }
  // Keep valid URL characters and existing escapes, then encode the rest as
  // the official verifier does. A literal "%" therefore stays as written.
  let path = percent_encode(path, keep="-._~!$%&'()*+,/:;=@[]|") catch {
    Invalid(reason) => raise Invalid(base + "/path: " + reason)
  }
  let query = request.get("query").unwrap_or(Json::empty_object())
  guard query is Object(params) else {
    raise Invalid(base + "/query: expected an object of string arrays")
  }
  let keys = params.keys().collect()
  keys.sort_by((a, b) => a.lexical_compare(b))
  let mut target = path
  let mut pairs = 0
  for key in keys {
    let field = base + "/query/" + pointer(key)
    guard params[key] is Array(values) && !values.is_empty() else {
      raise Invalid(
        field +
        ": query values must be nonempty string arrays; bare/null parameters unsupported",
      )
    }
    let encoded_key = percent_encode(key) catch {
      Invalid(reason) => raise Invalid(field + ": " + reason)
    }
    for index, value in values {
      let at = field + "/" + index.to_string()
      guard value is String(text) else {
        raise Invalid(
          at + ": query values must be strings; no coercion is performed",
        )
      }
      pairs += 1
      if pairs > 256 {
        raise Invalid(at + ": query exceeds 256 name/value pairs")
      }
      let separator = if pairs == 1 { "?" } else { "&" }
      let encoded = percent_encode(text) catch {
        Invalid(reason) => raise Invalid(at + ": " + reason)
      }
      target += separator + encoded_key + "=" + encoded
      if target.length() > 8192 {
        raise Invalid(at + ": request target exceeds 8192 code units")
      }
    }
  }
  if target.length() > 8192 {
    raise Invalid(base + "/path: request target exceeds 8192 code units")
  }
  target
}

///|
/// The exact origin-relative target used by Send and PostJson, including query pairs.
/// Query names sort lexically; repeated values keep their declared order.
///
/// ```mbt check
/// test {
///   let plan = @accordprobe.compile(
///     (
///       #|{"consumer":{"name":"ui"},"provider":{"name":"api"},"metadata":{"pactSpecification":{"version":"3.0.0"}},"interactions":[{"description":"search","request":{"method":"GET","path":"/search","query":{"q":["a+b"]}},"response":{"status":200,"body":true}}]}
///     ),
///   )
///   assert_eq(plan.request_target(0), "/search?q=a%2Bb")
/// }
/// ```
pub fn Contract::request_target(
  self : Contract,
  index : Int32,
) -> String raise ContractError {
  guard self.requests.get(index) is Some(request) else {
    raise Invalid("interaction index out of range")
  }
  request.target
}
