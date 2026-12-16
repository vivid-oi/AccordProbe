///|
fn url_parts(url : String) -> (String, String) raise {
  let offset = if url.has_prefix("http://") {
    7
  } else if url.has_prefix("https://") {
    8
  } else {
    fail("URL must use http:// or https://")
  }
  if url.to_array().any(c => c <= ' ' || c == '\u007f' || c == '\\') ||
    url.contains("?") ||
    url.contains("#") ||
    url.contains("@") {
    fail("URL cannot contain credentials, query, fragment or whitespace")
  }
  let mut split = url.length()
  for i = offset; i < url.length(); i = i + 1 {
    if url.code_unit_at(i) == '/' {
      split = i
      break
    }
  }
  if split == offset || url[offset:split].contains("%") {
    fail("invalid URL authority")
  }
  (
    url[:split].to_owned(),
    if split == url.length() {
      "/"
    } else {
      url[split:].to_owned()
    },
  )
}

///|
async fn exchange(
  origin : String,
  path : String,
  payload : String?,
) -> (Int32, String, String) {
  @async.with_timeout(5000, async fn() {
    let client = @wire.Client::Client(origin)
    defer client.close()
    let headers : @wire.Headers = Map([])
    if payload is Some(_) {
      headers[@wire.CaseInsensitiveString("content-type")] = "application/json"
    }
    client.request(
      if payload is Some(_) {
        Post
      } else {
        Get
      },
      path[:],
      extra_headers=headers,
    )
    if payload is Some(body) {
      client.write(body)
    }
    let response = client.end_request()
    let chunks = @buffer.Buffer()
    let mut size = 0
    while client.read_some(max_len=16384) is Some(chunk) {
      size += chunk.length()
      if size > 1000000 {
        fail("HTTP body exceeds 1 MB")
      }
      chunks.write_bytesview(chunk)
    }
    let body = @utf8.decode(chunks.to_bytes()) catch {
      _ => fail("HTTP body is not valid UTF-8")
    }
    (
      response.code,
      response.headers
      .get(@wire.CaseInsensitiveString("content-type"))
      .unwrap_or(""),
      body,
    )
  })
}

///|
/// Execute the portable session against one explicit HTTP(S) origin. State hooks
/// receive {state, params, action: setup|teardown}; any non-2xx status is failure.
/// No redirects, retries, authentication or Pact Broker calls are added.
pub async fn verify(
  contract : @accordprobe.Contract,
  base_url : String,
  state_url? : String,
) -> @accordprobe.Session {
  let (origin, base_path) = url_parts(base_url)
  if base_path != "/" {
    fail("provider base URL must be an origin without a path prefix")
  }
  // Preflight all interactions before invoking any provider/state hook.
  let mut needs_state = false
  for i in 0..<contract.count() {
    if contract.interaction(i) is { "providerStates": Array(a), .. } &&
      !a.is_empty() {
      needs_state = true
    }
  }
  let hook = match state_url {
    Some(url) => Some(url_parts(url))
    None => None
  }
  if needs_state && hook is None {
    fail("contract needs provider states: supply a state URL")
  }
  let session = @accordprobe.Session::new(contract)
  while true {
    let action = session.action()
    let event : @accordprobe.Event = try {
      match action {
        Done => break
        Send(path) => {
          let (code, content_type, body) = exchange(origin, path, None)
          @accordprobe.Response(code, content_type, body)
        }
        PostJson(path, payload) => {
          let (code, content_type, body) = exchange(origin, path, Some(payload))
          @accordprobe.Response(code, content_type, body)
        }
        Setup(name, params) | Cleanup(name, params) => {
          guard hook is Some((host, path)) else { fail("missing state hook") }
          let operation = if action is Setup(_, _) {
            "setup"
          } else {
            "teardown"
          }
          let payload : Json = {
            "state": name,
            "params": params,
            "action": operation,
          }
          let (code, _, _) = exchange(host, path, Some(payload.stringify()))
          if code < 200 || code >= 300 {
            fail("state hook returned HTTP " + code.to_string())
          }
          @accordprobe.Ack
        }
      }
    } catch {
      e => @accordprobe.Failed(e.to_string())
    }
    session.accept(event)
  }
  session
}
