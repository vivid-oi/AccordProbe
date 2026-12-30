///|
let head = "{\"consumer\":{\"name\":\"desk\"},\"provider\":{\"name\":\"library\"},\"metadata\":{\"pactSpecification\":{\"version\":\"3.0.0\"}},"

///|
async test "a provider state may record null parameters" {
  let source = head +
    "\"interactions\":[{\"description\":\"renew\",\"providerStates\":[{\"name\":\"a loan\",\"params\":{\"id\":7}},{\"name\":\"open\",\"params\":null}],\"request\":{\"method\":\"GET\",\"path\":\"/loans/1\",\"generators\":{\"path\":{\"type\":\"ProviderState\",\"expression\":\"/loans/\u0024{id}\"}}},\"response\":{\"status\":204}},{\"description\":\"list\",\"providerStates\":null,\"request\":{\"method\":\"GET\",\"path\":\"/loans\",\"generators\":{\"path\":{}}},\"response\":{\"status\":204}}]}"
  let sent = []
  let hooks = []
  let result = @accordprobe.verify_provider(
    source,
    plan => {
      sent.push(plan.target)
      plan.check(204, Map([]), b"")
    },
    hook=(name, params, setup) => {
      if setup {
        hooks.push((name, params.stringify()))
      }
      ""
    },
  )
  assert_eq(result.code, 0)
  assert_eq(sent, ["/loans/7", "/loans"])
  assert_eq(hooks, [("a loan", "{\"id\":7}"), ("open", "{}")])
}

///|
async test "messages accept null and empty optional fields" {
  for
    fields in [
      "\"providerStates\":[{\"name\":\"open\",\"params\":null}]", "\"providerStates\":null",
      "\"matchingRules\":null", "\"generators\":null", "\"generators\":{\"body\":{},\"metadata\":{},\"path\":null}",
    ] {
    let source = head +
      "\"messages\":[{\"description\":\"due\",\"contents\":{\"loan\":1},\"metadata\":{\"contentType\":\"application/json\"}," +
      fields +
      "}]}"
    for (loan, code) in [(1, 0), (2, 1)] {
      let body = "{\"loan\":\{loan}}"
      let result = @accordprobe.verify_delivery(source, _ => {
        ("application/json", "", @utf8.encode(body))
      })
      assert_eq(result.code, code)
      let found = @accordprobe.verify_messages(source, action => {
        if action is Produce(_) {
          "{\"contents\":" +
          body +
          ",\"metadata\":{\"contentType\":\"application/json\"}}"
        } else {
          ""
        }
      })
      assert_eq(found.length(), code)
    }
  }
}
