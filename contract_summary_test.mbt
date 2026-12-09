///|
test "compiled summary preserves interaction order and excludes payloads" {
  let root = @accordprobe.parse_json(fixture())
  guard root is Object(fields) && fields["interactions"] is Array(items) else {
    fail("fixture")
  }
  items.push({
    "description": "create",
    "request": {
      "method": "POST",
      "path": "/orders",
      "body": { "password": "payload-secret" },
      "query": { "token": ["query-secret"] },
    },
    "response": { "status": 204 },
    "providerStates": [
      { "name": "tenant exists", "params": { "id": "state-secret" } },
    ],
  })
  let plan = @accordprobe.compile(root.stringify())
  let summary = plan.summary()
  guard summary
    is {
      "interactions": [
        {
          "description": String("lookup"),
          "method": String("GET"),
          "asserts_body": True,
          ..
        },
        {
          "description": String("create"),
          "method": String("POST"),
          "path": String("/orders"),
          "expected_status": Number(204.0, ..),
          "asserts_body": False,
          "provider_states": [String("tenant exists")],
          ..
        },
      ],
      ..
    } else {
    fail(summary.stringify())
  }
  assert_true(!summary.stringify().contains("-secret"))
  assert_eq(@accordprobe.compile(plan.encode()).summary(), summary)
  guard summary is Object(detached) else { fail("summary") }
  detached["provider"] = Json("overwritten")
  assert_true(plan.summary() != summary)
}
