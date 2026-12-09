///|
fn response_contract(response : Json) -> @accordprobe.Contract raise {
  guard response is Object(o) else { fail("expected response object") }
  o["status"] = Json(200)
  let pact : Json = {
    "consumer": { "name": "upstream-vector" },
    "provider": { "name": "local-handler" },
    "metadata": { "pactSpecification": { "version": "3.0.0" } },
    "interactions": [
      {
        "description": "upstream response",
        "request": { "method": "GET", "path": "/" },
        "response": Json(o),
      },
    ],
  }
  @accordprobe.compile(pact.stringify())
}

///|
test "selected upstream V3 body vectors use original expected outcomes" {
  let mut supported = 0
  let mut refused = 0
  for (name, text) in upstream_cases() {
    guard @accordprobe.parse_json(text)
      is {
        "match": expected_match,
        "expected": expected,
        "actual": { "body"? : body, "headers": Object(headers), .. },
        ..
      } else {
      fail("unexpected upstream format: " + name)
    }
    if name == "objects in array with type mismatching.json" {
      assert_true(
        (Some(response_contract(expected)) catch { _ => None }) is None,
      )
      refused += 1
      continue
    }
    let plan = response_contract(expected)
    let content_type = match headers.get("Content-Type") {
      Some(String(s)) => s
      _ => ""
    }
    let diffs = plan.match_response(
      0,
      200,
      content_type,
      body.map(v => v.stringify()).unwrap_or(""),
    )
    if Json(diffs.is_empty()) != expected_match {
      fail("upstream mismatch: " + name)
    }
    assert_eq(@accordprobe.compile(plan.encode()).encode(), plan.encode())
    supported += 1
  }
  assert_eq(supported, 17)
  assert_eq(refused, 1)
}
