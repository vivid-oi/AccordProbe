///|
test "an omitted body asserts status and declared headers only" {
  let plan = response_contract({
    "headers": { "Content-Type": "application/json" },
  })
  assert_eq(plan.match_response(0, 200, "application/json", "").length(), 0)
  assert_eq(
    plan.match_response(0, 200, "application/json", "opaque UTF-8").length(),
    0,
  )
  assert_eq(plan.match_response(0, 201, "", "").map(d => d.path), [
    "/status", "/headers/content-type",
  ])
  let reloaded = @accordprobe.compile(plan.encode())
  guard reloaded.interaction(0) is { "response": Object(response), .. } else {
    fail("expected response")
  }
  assert_eq(response.get("body"), None)
  assert_eq(reloaded.encode(), plan.encode())
}

///|
test "a null or empty example expects a response without body bytes" {
  for example in [Json(null), Json("")] {
    let plan = response_contract({ "body": example })
    assert_eq(plan.match_response(0, 200, "", ""), [])
    for body in ["null", "\"\"", "{}", "0", " "] {
      assert_eq(plan.match_response(0, 200, "", body).map(d => d.path), [
        "/body",
      ])
    }
    assert_eq(plan.match_response(0, 404, "", "x").map(d => d.path), [
      "/status", "/body",
    ])
  }
  let nested = response_contract({ "body": { "note": null } })
  assert_eq(nested.match_response(0, 200, "", "{\"note\":null}"), [])
  assert_eq(nested.match_response(0, 200, "", "").map(d => d.path), ["/body"])
}

///|
test "a body rule cannot be skipped when the example is absent" {
  let bad : Json = {
    "matchingRules": { "body": { "$": { "matchers": [{ "match": "type" }] } } },
  }
  assert_true((Some(response_contract(bad)) catch { _ => None }) is None)
  let plan = response_contract({ "matchingRules": { "body": {} } })
  let session = @accordprobe.Session::new(plan)
  session.accept(Response(200, "", ""))
  assert_eq(session.exit_code(), 0)
}
