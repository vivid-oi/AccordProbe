///|
priv struct Received {
  code : Int32
  headers : Map[String, String]
  cookies : Array[String]
  bytes : Bytes
}

///|
async fn transfer(
  origin : String,
  verb : String,
  target : String,
  headers : Map[String, String],
  payload : Bytes?,
) -> Received {
  @async.with_timeout(5000, async fn() {
    let h : @wire.Headers = Map([])
    for k, v in headers {
      h[@wire.CaseInsensitiveString(k)] = v
    }
    let client = @wire.Client::Client(origin, headers=h)
    defer client.close()
    let meth : @wire.RequestMethod = match verb {
      "GET" => Get
      "POST" => Post
      "PATCH" => Patch
      "PUT" => Put
      "DELETE" => Delete
      "HEAD" => Head
      "OPTIONS" => Options
      _ => fail("invalid method")
    }
    let extra : @wire.Headers = Map([])
    if payload is Some(b) {
      extra[@wire.CaseInsensitiveString("content-length")] = b
        .length()
        .to_string()
    }
    client.request(meth, target[:], extra_headers=extra)
    if payload is Some(b) && !b.is_empty() {
      client.write(b)
    }
    let reply = client.end_request()
    let output = @buffer.Buffer()
    let mut size = 0
    if verb != "HEAD" {
      while client.read_some(max_len=16384) is Some(chunk) {
        size += chunk.length()
        if size > 1000000 {
          fail("HTTP body exceeds 1 MB")
        }
        output.write_bytesview(chunk)
      }
    }
    let fields = Map([])
    for name, value in reply.headers {
      fields[name.to_string().to_lower()] = value
    }
    {
      code: reply.code,
      headers: fields,
      cookies: reply.cookies.map(cookie_line),
      bytes: output.to_bytes(),
    }
  })
}

///|
/// Send one validated request. No retries or automatic redirects.
pub async fn replay(
  origin : String,
  plan : @accordprobe.Exchange,
) -> Array[@accordprobe.Mismatch] {
  let (host, path) = url_parts(origin)
  guard path == "/" else { fail("expected provider origin") }
  let reply = transfer(
    host,
    plan.verb,
    plan.target,
    plan.request_headers(),
    plan.payload,
  )
  let pairs = []
  for key, value in reply.headers {
    pairs.push((key, value))
  }
  for value in reply.cookies {
    pairs.push(("set-cookie", value))
  }
  plan.check_lines(reply.code, pairs, reply.bytes)
}

///|
async fn change_state(
  url : String,
  name : String,
  params : Json,
  setup : Bool,
) -> String {
  let (host, path) = url_parts(url)
  let payload : Json = {
    "action": if setup {
      "setup"
    } else {
      "teardown"
    },
    "state": name,
    "params": params,
  }
  let (code, _, body) = exchange(host, path, Some(payload.stringify()))
  guard code >= 200 && code < 300 else { fail("state change failed") }
  body
}

///|
pub async fn provider(
  source : String,
  origin : String,
  state_url? : String,
  now~ : String = "",
) -> @accordprobe.Verification {
  let (_, path) = url_parts(origin)
  guard path == "/" else { fail("expected provider origin") }
  if state_url is Some(url) {
    ignore(url_parts(url))
    @accordprobe.verify_provider(
      source,
      plan => replay(origin, plan),
      hook=(name, params, setup) => change_state(url, name, params, setup),
      now~,
    )
  } else {
    @accordprobe.verify_provider(source, plan => replay(origin, plan), now~)
  }
}

///|
pub async fn messages(
  source : String,
  url : String,
  now~ : String = "",
) -> @accordprobe.Verification {
  let (host, path) = url_parts(url)
  @accordprobe.verify_delivery(
    source,
    async fn(post) {
      let response = transfer(
        host,
        "POST",
        path,
        { "content-type": "application/json" },
        Some(@utf8.encode(post.stringify())),
      )
      guard response.code >= 200 && response.code < 300 else {
        fail("message endpoint failed")
      }
      (
        response.headers.get("content-type").unwrap_or(""),
        response.headers.get("pact-message-metadata").unwrap_or(""),
        response.bytes,
      )
    },
    now~,
  )
}

///|
fn cookie_line(cookie : @wire.Cookie) -> String {
  let parts = [cookie.name + "=" + cookie.value]
  if cookie.path is Some(p) {
    parts.push("Path=" + p)
  }
  if cookie.expires_raw is Some(t) {
    parts.push("Expires=" + t)
  }
  if cookie.max_age is Some(n) {
    parts.push("Max-Age=" + n.to_string())
  }
  if cookie.domain is Some(d) {
    parts.push("Domain=" + d)
  }
  if cookie.secure {
    parts.push("Secure")
  }
  if cookie.http_only {
    parts.push("HttpOnly")
  }
  for ext in cookie.extensions {
    parts.push(ext)
  }
  parts.join("; ")
}
