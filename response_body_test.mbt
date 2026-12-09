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
test "JSON null and empty string differ from zero response bytes" {
  let null_body = response_contract({ "body": null })
  assert_eq(null_body.match_response(0, 200, "", "null").length(), 0)
  assert_eq(null_body.match_response(0, 200, "", "").map(d => d.path), ["/body"])
  let empty_string = response_contract({ "body": "" })
  assert_eq(empty_string.match_response(0, 200, "", "\"\"").length(), 0)
  assert_eq(empty_string.match_response(0, 404, "", "").map(d => d.path), [
    "/status", "/body",
  ])
  assert_true(
    (Some(empty_string.match_response(0, 200, "", " ")) catch { _ => None })
    is None,
  )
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
