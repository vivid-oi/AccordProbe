///|
test "wire round trips across methods and content families" {
  for verb in ["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS", "HEAD"] {
    let req : Json = {
      "method": verb,
      "path": "/a",
      "headers": { "Accept": ["text/xml", "text/plain"] },
    }
    let plan = @accordprobe.prepare_exchange(
      req.stringify(),
      "{\"status\":204}",
    )
    assert_eq(plan.request_headers()["accept"], "text/xml, text/plain")
    assert_eq(plan.check(204, Map([]), b""), [])
  }
  for
    (media, body, bytes) in [
      ("application/octet-stream", "AAH/", b"\x00\x01\xff"),
      ("text/plain", "tea", b"tea"),
      ("application/xml", "<a/>", b"<a/>"),
    ] {
    let h : Map[String, String] = { "content-type": media }
    let req : Json = {
      "method": "PUT",
      "path": "/a",
      "headers": Json(h),
      "body": body,
    }
    let res : Json = { "status": 200, "headers": Json(h), "body": body }
    let plan = @accordprobe.prepare_exchange(req.stringify(), res.stringify())
    assert_eq(plan.payload, Some(bytes))
    assert_eq(plan.check(200, h, bytes), [])
  }
}

///|
test "wire preflight rejects header injection and transport overrides" {
  for
    headers in [
      Json({ "Host": "bad" }),
      Json({ "x": "a\r\nb" }),
      Json({ "Content-Length": "1" }),
      Json({ "Connection": "close" }),
    ] {
    let req : Json = { "method": "GET", "path": "/", "headers": headers }
    assert_true(
      (Some(@accordprobe.prepare_exchange(req.stringify(), "{\"status\":200}")) catch {
        _ => None
      })
      is None,
    )
  }
}
