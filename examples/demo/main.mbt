///|
fn main raise {
  let c = @accordprobe.compile(
    (
      #|{"consumer":{"name":"ui"},"provider":{"name":"api"},"metadata":{"pactSpecification":{"version":"3.0.0"}},"interactions":[{"description":"health","request":{"method":"GET","path":"/health"},"response":{"status":200,"body":{"healthy":true}}}]}
    ),
  )
  assert_eq(
    c.match_response(0, 200, "application/json", "{\"healthy\":true}").length(),
    0,
  )
  assert_eq(
    c.match_response(0, 200, "application/json", "{\"healthy\":false}").length(),
    1,
  )
  println("Expected provider passes; changed boolean fails at /body/healthy")
}
