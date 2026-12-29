///|
fn undeclared(body : Json, rules : Json) -> @accordprobe.Exchange raise {
  let response : Json = {
    "status": 200,
    "body": body,
    "matchingRules": { "body": rules },
  }
  @accordprobe.prepare_exchange(
    "{\"method\":\"GET\",\"path\":\"/\"}",
    response.stringify(),
  )
}

///|
test "an undeclared response body is read by its shape" {
  for
    (example, wire, same, other) in [
      (
        Json("OK"),
        b"OK",
        ["text/plain; charset=utf-8"],
        ["text/html", "application/json"],
      ),
      (
        "<html><p>x</p></html>",
        b"<html><p>x</p></html>",
        ["text/html"],
        ["text/plain"],
      ),
      (
        "<a>1</a>",
        b"<a>\n1</a>",
        ["application/xml", "text/xml", "application/soap+xml"],
        ["text/plain", "application/json"],
      ),
      (
        { "a": 1 },
        b"{ \"a\": 1 }",
        ["application/json", "application/hal+json; charset=utf-8"],
        ["text/plain", "text/html"],
      ),
      ("{\"a\":1}", b"{ \"a\": 1 }", ["application/json"], ["text/plain"]),
      ("5", b"\"5\"", ["application/json"], ["text/plain"]),
      ("123 Main St", b"123 Main St", ["text/plain"], ["application/json"]),
      ("<b>bold</b> text", b"<b>bold</b> text", ["text/plain"], ["text/xml"]),
    ] {
    let plan = undeclared(example, {})
    assert_eq(plan.check(200, Map([]), wire), [])
    for media in same {
      assert_eq(plan.check(200, { "Content-Type": media }, wire), [])
    }
    for media in other {
      let found = plan.check(201, { "Content-Type": media }, wire)
      assert_eq(found.map(d => d.path), ["/status", "/body"])
      assert_true(found[1].reason.has_prefix("expected "))
    }
    assert_eq(plan.check(200, Map([]), b"").map(d => d.path), ["/body"])
  }
}

///|
test "rules reach inside undeclared XML and JSON text" {
  let xml = undeclared("<a><n>1</n></a>", {
    "$.a.n.#text": { "matchers": [{ "match": "integer" }] },
  })
  let json = undeclared("{\"n\":1}", {
    "$.n": { "matchers": [{ "match": "type" }] },
  })
  for
    (plan, good, bad, path) in [
      (xml, b"<a><n>7</n></a>", b"<a><n>x</n></a>", "/body/a/n/0/#text"),
      (json, b"{\"n\":7}", b"{\"n\":\"x\"}", "/body/n"),
    ] {
    assert_eq(plan.check(200, Map([]), good), [])
    assert_eq(plan.check(200, Map([]), bad).map(d => d.path), [path])
  }
}

///|
test "a declared text body cannot be empty" {
  for media in ["text/plain", "text/csv", "application/yaml"] {
    let response : Json = {
      "status": 200,
      "headers": { "Content-Type": Json(media) },
      "body": "a",
      "matchingRules": {
        "body": { "$": { "matchers": [{ "match": "type" }] } },
      },
    }
    let plan = @accordprobe.prepare_exchange(
      "{\"method\":\"GET\",\"path\":\"/\"}",
      response.stringify(),
    )
    let headers = Map([("Content-Type", media)])
    assert_eq(plan.check(200, headers, b"b"), [])
    assert_eq(plan.check(200, headers, b"").map(d => d.path), ["/body"])
  }
}

///|
test "an undeclared request body is sent as written" {
  for
    (body, wire, media) in [
      (Json("hello"), Some(b"hello"), None),
      ("<a>1</a>", Some(b"<a>1</a>"), None),
      ("", Some(b""), None),
      ("{\"a\": 1}", Some(b"{\"a\": 1}"), Some("application/json")),
      ("5", Some(b"\"5\""), Some("application/json")),
      ({ "a": 1 }, Some(b"{\"a\":1}"), Some("application/json")),
      (null, None, None),
    ] {
    let request : Json = { "method": "POST", "path": "/", "body": body }
    let plan = @accordprobe.prepare_exchange(
      request.stringify(),
      "{\"status\":200}",
    )
    assert_eq(plan.payload, wire)
    assert_eq(plan.request_headers().get("content-type"), media)
  }
  // Request rules still check their own example.
  let ruled = fn(text : String) -> Json {
    {
      "method": "POST",
      "path": "/",
      "body": Json(text),
      "matchingRules": {
        "body": { "$.a.#text": { "matchers": [{ "match": "integer" }] } },
      },
    }
  }
  assert_eq(
    @accordprobe.prepare_exchange(
      ruled("<a>1</a>").stringify(),
      "{\"status\":200}",
    ).payload,
    Some(b"<a>1</a>"),
  )
}
