///|
priv struct RequestExample {
  target : String
  post_body : String?
}

///|
fn compile_request(value : Json) -> RequestExample raise ContractError {
  guard value is Object(fields) else {
    raise Invalid("request: expected object")
  }
  match req(fields, "method") {
    String("GET") => {
      let request = object(value, ["method", "path", "query"], "request")
      { target: compile_target(request), post_body: None, }
    }
    String("POST") => {
      let request = object(
        value,
        ["method", "path", "query", "headers", "body"],
        "request",
      )
      if request.get("headers") is Some(h) {
        let headers = object(
          h,
          ["Content-Type", "content-type"],
          "request/headers",
        )
        if headers.length() > 1 {
          raise Invalid("request/headers: duplicate Content-Type")
        }
        for header in headers.values() {
          guard header
            is (String("application/json") | [String("application/json")]) else {
            raise Invalid("request/headers: POST requires application/json")
          }
        }
      }
      let body = req(request, "body")
      guard body is (Object(_) | Array(_)) else {
        raise Invalid("request/body: POST requires a JSON object or array")
      }
      { target: compile_target(request), post_body: Some(body.stringify()), }
    }
    _ => raise Invalid("only GET and POST supported")
  }
}
