///|
test "selection preserves original order and aligned compiled behavior" {
  let source = @accordprobe.parse_json(fixture())
  guard source is Object(root) && root["interactions"] is Array(items) else {
    fail("fixture")
  }
  items.push({
    "description": "update",
    "request": {
      "method": "POST",
      "path": "/update",
      "body": { "id": 4 },
      "query": { "mode": ["test"] },
    },
    "response": {
      "status": 200,
      "headers": { "Content-Type": "application/json; charset=utf-8" },
      "body": { "enabled": true },
      "matchingRules": {
        "body": { "$.enabled": { "matchers": [{ "match": "type" }] } },
      },
    },
  })
  items.push({
    "description": "health",
    "request": { "method": "GET", "path": "/health" },
    "response": { "status": 204 },
  })
  let plan = @accordprobe.compile(source.stringify())
  let selected = plan.select(["health", "update"])
  assert_eq(selected.count(), 2)
  assert_eq(plan.count(), 3)
  assert_eq(selected.request_target(0), "/update?mode=test")
  assert_eq(selected.request_target(1), "/health")
  assert_eq(
    @accordprobe.compile(selected.encode()).summary(),
    selected.summary(),
  )
  let session = @accordprobe.Session::new(selected)
  assert_true(session.action() is PostJson("/update?mode=test", "{\"id\":4}"))
  session.accept(
    Response(200, "application/json; charset=utf-8", "{\"enabled\":false}"),
  )
  assert_true(session.action() is Send("/health"))
  session.accept(Response(204, "", ""))
  assert_eq(session.exit_code(), 0)
}

///|
test "empty, unknown and duplicate selection never yields a runnable plan" {
  let source = @accordprobe.parse_json(fixture())
  guard source is Object(root) && root["interactions"] is Array(items) else {
    fail("fixture")
  }
  items.push({
    "description": "other",
    "request": { "method": "GET", "path": "/other" },
    "response": { "status": 204 },
  })
  let plan = @accordprobe.compile(source.stringify())
  for invalid in [[], ["LOOKUP"], ["lookup", "missing"], ["lookup", "lookup"]] {
    assert_true((Some(plan.select(invalid[:])) catch { _ => None }) is None)
  }
  assert_eq(plan.select(["lookup"]).request_target(0), "/items/7")
}
