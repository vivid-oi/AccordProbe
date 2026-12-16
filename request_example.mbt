///|
priv struct RequestExample {
  target : String
  post_body : String?
}

///|
fn compile_request(
  value : Json,
  path : String,
) -> RequestExample raise ContractError {
  guard value is Object(fields) else {
    raise Invalid(path + ": expected object")
  }
  match req(fields, "method", path) {
    String("GET") => {
      let request = object(value, ["method", "path", "query"], path)
      { target: compile_target(request, path), post_body: None, }
    }
    String("POST") => {
      let request = object(
        value,
        ["method", "path", "query", "headers", "body"],
        path,
      )
      if content_type_header(request.get("headers"), path + "/headers")
        is Some((field, raw)) {
        guard parse_json_media(raw) is Some(JsonOnly) else {
          raise Invalid(
            field + ": POST requires application/json without parameters",
          )
        }
      }
      let body = req(request, "body", path)
      guard body is (Object(_) | Array(_)) else {
        raise Invalid(path + "/body: POST requires a JSON object or array")
      }
      {
        target: compile_target(request, path),
        post_body: Some(body.stringify()),
      }
    }
    _ => raise Invalid(path + "/method: only GET and POST supported")
  }
}
