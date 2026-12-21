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
