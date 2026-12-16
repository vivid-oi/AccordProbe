///|
fn with_request(request : Json) -> @accordprobe.Contract raise {
  let source = @accordprobe.parse_json(fixture())
  guard source is Object(root) && root["interactions"] is [Object(interaction)] else {
    fail("fixture shape")
  }
  interaction["request"] = request
  @accordprobe.compile(source.stringify())
}

///|
test "POST exposes a reproducible target and complete structured body" {
  let body : Json = {
    "sku": "茶🍵",
    "quantity": 2,
    "items": [true, null, { "note": "a&b" }],
  }
  let plan = with_request({
    "method": "POST",
    "path": "/orders",
    "query": { "mode": ["preview"] },
    "headers": { "Content-Type": ["application/json"] },
    "body": body,
  })
  let encoded = plan.encode()
  let reloaded = @accordprobe.compile(encoded)
  assert_eq(reloaded.encode(), encoded)
  assert_eq(reloaded.request_target(0), "/orders?mode=preview")
  guard reloaded.interaction(0) is { "request": Object(request), .. } else {
    fail("request")
  }
  request["body"] = []
  let run = @accordprobe.Session::new(reloaded)
  guard run.action() is PostJson("/orders?mode=preview", payload) else {
    fail("POST action")
  }
  assert_eq(@accordprobe.parse_json(payload), body)
  guard run.action() is PostJson(_, repeated) else { fail("POST action") }
  assert_eq(repeated, payload)
  run.accept(
    Response(200, "", "{\"id\":9,\"name\":\"item\",\"tags\":[\"one\"]}"),
  )
  assert_eq(run.exit_code(), 0)
}

///|
test "POST header names are case insensitive and survive round trips" {
  for
    key in [
      "Content-Type", "content-type", "Content-type", "CONTENT-TYPE", "cOnTeNt-TyPe",
    ] {
    for value in [Json("application/json"), Json([Json("Application/JSON")])] {
      let headers : Map[String, Json] = Map([(key, value)])
      let plan = with_request({
        "method": "POST",
        "path": "/orders",
        "headers": Json(headers),
        "body": { "id": 7 },
      })
      let copy = @accordprobe.compile(plan.encode())
      assert_eq(copy.encode(), plan.encode())
      guard copy.interaction(0)
        is { "request": { "headers": Object(saved), .. }, .. } else {
        fail("headers")
      }
      assert_eq(saved[key], value)
      assert_true(
        @accordprobe.Session::new(copy).action()
        is PostJson("/orders", "{\"id\":7}"),
      )
    }
  }
}

///|
test "POST rejects unsupported bodies headers and rules before exposing an action" {
  let unsupported : Array[Json] = [
    {
      "method": "POST",
      "path": "/orders",
      "body": {},
      "headers": {
        "CONTENT-TYPE": "application/json",
        "Content-type": "application/json",
      },
    },
    {
      "method": "POST",
      "path": "/orders",
      "body": {},
      "headers": { "CONTENT-TYPE": "application/json; charset=utf-8" },
    },
    { "method": "POST", "path": "/orders" },
    { "method": "POST", "path": "/orders", "body": null },
    { "method": "POST", "path": "/orders", "body": "{}" },
    {
      "method": "POST",
      "path": "/orders",
      "body": {},
      "headers": { "Content-Type": "text/plain" },
    },
    {
      "method": "POST",
      "path": "/orders",
      "body": {},
      "headers": {
        "Content-Type": "application/json",
        "content-type": "application/json",
      },
    },
    {
      "method": "POST",
      "path": "/orders",
      "body": {},
      "headers": { "Content-Type": ["application/json", "application/json"] },
    },
    {
      "method": "POST",
      "path": "/orders",
      "body": {},
      "headers": { "X-Foo": "bar" },
    },
    { "method": "POST", "path": "/orders", "body": {}, "generators": {} },
    { "method": "POST", "path": "/orders", "body": {}, "matchingRules": {} },
    { "method": "GET", "path": "/orders", "body": [] },
  ]
  for request in unsupported {
    assert_true((Some(with_request(request)) catch { _ => None }) is None)
  }
  let plan = with_request({ "method": "POST", "path": "/orders", "body": [] })
  assert_true(
    @accordprobe.Session::new(plan).action() is PostJson("/orders", "[]"),
  )
  assert_true(
    @accordprobe.Session::new(@accordprobe.compile(fixture())).action()
    is Send("/items/7"),
  )
}
