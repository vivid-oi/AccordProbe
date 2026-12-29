///|
async test "malformed metadata is an execution error, other messages still run" {
  let src =
    #|{"consumer":{"name":"c"},"provider":{"name":"p"},"metadata":{"pactSpecification":{"version":"3.0.0"}},"messages":[{"description":"a","contents":1},{"description":"b","contents":2}]}
  let result = @accordprobe.verify_delivery(src, post => {
    (
      "application/json",
      if post is { "description": "a", .. } {
        "!!!!"
      } else {
        ""
      },
      b"1",
    )
  })
  assert_eq(result.code, 2)
  assert_true(
    result.junit().contains("tests=\"2\" failures=\"1\" errors=\"1\""),
  )
  assert_true(result.junit().contains("/messages/1/contents"))
}

///|
async test "messages sharing a description are fetched with their own states" {
  let source =
    #|{"consumer":{"name":"c"},"provider":{"name":"p"},"metadata":{"pactSpecification":{"version":"3.0.0"}},"messages":[{"description":"order","providerStates":[{"name":"paid"}],"contents":"id=1&state=paid","metadata":{"contentType":"application/x-www-form-urlencoded"}},{"description":"order","providerStates":[{"name":"open"}],"contents":{"state":"open"}}]}
  let result = @accordprobe.verify_delivery(source, post => {
    if post is { "providerStates": [{ "name": "paid", .. }], .. } {
      ("application/x-www-form-urlencoded", "", b"state=paid&id=1")
    } else {
      ("application/json", "", b"{\"state\":\"closed\"}")
    }
  })
  assert_eq(result.code, 1)
  assert_true(result.junit().contains("name=\"order (given paid)\"/>"))
  assert_true(result.junit().contains("name=\"order (given open)\">"))
}

///|
async test "stored HTTP and message contracts run through both verifiers" {
  let stored_contract =
    #|{"_id":"0","createdAt":"2026-12-30T00:00:00+00:00","_links":{"self":{"href":"http://broker/pacts/1"}},"consumer":{"name":"ui"},"provider":{"name":"api"},"metadata":{"pactSpecification":{"version":"3.0.0"}},"interactions":[{"_id":"7f","description":"read","request":{"method":"GET","path":"/notes/été 1"},"response":{"status":200,"headers":{"Content-Type":"application/json"},"body":{"day":"2024-02-29"},"matchingRules":{"status":{},"header":{},"path":{"combine":"AND","matchers":[]},"body":{"$.day":{"combine":"AND","matchers":[{"match":"date","date":"yyyy-MM-dd"}]}}}}}]}
  let mut target = ""
  let result = @accordprobe.verify_provider(stored_contract, plan => {
    target = plan.target
    plan.check(
      200,
      { "content-type": "application/json" },
      b"{\"day\":\"2026-12-30\"}",
    )
  })
  assert_eq(result.code, 0)
  assert_eq(target, "/notes/%C3%A9t%C3%A9%201")
  let message =
    #|{"createdAt":"x","_links":{},"consumer":{"name":"c"},"provider":{"name":"p"},"metadata":{"pactSpecification":{"version":"3.0.0"}},"messages":[{"_id":"1","description":"m","contents":{"id":1},"matchingRules":{"body":{},"metadata":{}}}]}
  let delivered = @accordprobe.verify_delivery(message, _ => {
    ("application/json", "", b"{\"id\":1}")
  })
  assert_eq(delivered.code, 0)
  assert_eq(
    @accordprobe.verify_messages(message, _ => "{\"contents\":{\"id\":1}}"),
    [],
  )
}
