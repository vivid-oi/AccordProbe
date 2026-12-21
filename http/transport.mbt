///|
priv struct Received {
  code : Int32
  headers : Map[String, String]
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
    { code: reply.code, headers: fields, bytes: output.to_bytes(), }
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
  plan.check(reply.code, reply.headers, reply.bytes)
}
