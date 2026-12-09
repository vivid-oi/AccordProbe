///|
test "large mismatch reports export completely and remain detached" {
  let plan = response_contract({
    "body": [1],
    "matchingRules": { "body": { "$": { "matchers": [{ "match": "type" }] } } },
  })
  let session = @accordprobe.Session::new(plan)
  let actual = Json(Array::make(25000, Json("wrong"))).stringify()
  session.accept(Response(200, "", actual))
  let report = session.report()
  assert_true(report.stringify().length() > 1000000)
  guard report is [{ "mismatches": Array(mismatches), "errors": [], .. }] else {
    fail("expected complete mismatch report")
  }
  assert_eq(mismatches.length(), 25000)
  assert_true(mismatches[24999] is { "path": String("/body/24999"), .. })
  guard mismatches[0] is Object(first) else { fail("expected mismatch") }
  first["path"] = Json("changed")
  guard session.report() is [{ "mismatches": Array(reloaded), .. }] else {
    fail("expected report")
  }
  assert_true(reloaded[0] is { "path": String("/body/0"), .. })
  assert_eq(session.exit_code(), 1)
}
