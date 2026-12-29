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
