///|
async test "setup values drive requests and conflicting context unwinds every attempted hook" {
  let source =
    #|{"consumer":{"name":"c"},"provider":{"name":"p"},"metadata":{"pactSpecification":{"version":"3.0.0"}},"interactions":[{"description":"dynamic","providerStates":[{"name":"A"},{"name":"B"}],"request":{"method":"PUT","path":"/orders/1","generators":{"path":{"type":"ProviderState","expression":"/orders/\u0024{id}"}}},"response":{"status":204}}]}
  for conflict in [false, true, false] {
    let log = []
    let result = @accordprobe.verify_provider(
      source,
      plan => {
        log.push(plan.target)
        []
      },
      hook=(name, _, _) => {
        log.push(name)
        if name == "B" && conflict {
          "{\"id\":43}"
        } else {
          "{\"id\":42}"
        }
      },
    )
    if conflict {
      assert_eq(result.code, 2)
      assert_eq(log, ["A", "B", "B", "A"])
      assert_true(result.junit().contains("conflicting provider values"))
    } else {
      assert_eq(result.code, 0)
      assert_eq(log, ["A", "B", "/orders/42", "B", "A"])
    }
  }
}
