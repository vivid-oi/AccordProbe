///|
fn borrowing(states : Json, expression : String) -> String {
  let document : Json = {
    "consumer": { "name": "desk" },
    "provider": { "name": "library" },
    "metadata": { "pactSpecification": { "version": "3.0.0" } },
    "interactions": [
      {
        "description": "renew",
        "providerStates": states,
        "request": {
          "method": "GET",
          "path": "/loans/1",
          "generators": {
            "path": { "type": "ProviderState", "expression": Json(expression) },
          },
        },
        "response": { "status": 204 },
      },
    ],
  }
  document.stringify()
}

///|
async test "recorded state parameters fill what the hook does not return" {
  let one : Json = { "name": "a loan", "params": { "id": 7, "kind": "book" } }
  let two : Json = { "name": "a renewal", "params": { "id": 9 } }
  for
    (states, returned, target) in [
      (Json([one]), "", "/loans/7-book"),
      (Json([one]), "{}", "/loans/7-book"),
      (Json([one]), "{\"id\":42}", "/loans/42-book"),
      (Json([one, two]), "", "/loans/9-book"),
      (Json([two, one]), "", "/loans/7-book"),
      (Json([one, two]), "{\"id\":42}", "/loans/42-book"),
    ] {
    let sent = []
    let result = @accordprobe.verify_provider(
      borrowing(states, "/loans/\u0024{id}-\u0024{kind}"),
      plan => {
        sent.push(plan.target)
        plan.check(204, Map([]), b"")
      },
      hook=(_, _, _) => returned,
    )
    assert_eq(result.code, 0)
    assert_eq(sent, [target])
  }
  let missing = @accordprobe.verify_provider(
    borrowing([one], "/loans/\u0024{shelf}"),
    _ => [],
    hook=(_, _, _) => "",
  )
  assert_eq(missing.code, 2)
  assert_true(missing.junit().contains("missing provider state key shelf"))
}

///|
async test "message states may repeat a parameter name" {
  let source =
    #|{"consumer":{"name":"c"},"provider":{"name":"p"},"metadata":{"pactSpecification":{"version":"3.0.0"}},"messages":[{"description":"due","providerStates":[{"name":"reader","params":{"id":1}},{"name":"loan","params":{"id":2}}],"contents":{"loan":0},"generators":{"body":{"$.loan":{"type":"ProviderState","expression":"${id}"}}},"metadata":{"contentType":"application/json"}}]}
  for (loan, code) in [(2, 0), (1, 1)] {
    let result = @accordprobe.verify_delivery(source, _ => {
      (
        "application/json; charset=utf-8",
        "",
        @utf8.encode("{\"loan\":\{loan}}"),
      )
    })
    assert_eq(result.code, code)
  }
  let seed = Bytes::make(32, b'\x01')
  for (context, loan) in [("{}", 2), ("{\"id\":5}", 5)] {
    let generation = @accordprobe.Generation::new(Provider, seed, context~)
    let differences = @accordprobe.verify_messages(
      source,
      action => {
        if action is Produce(_) {
          "{\"contents\":{\"loan\":\{loan}},\"metadata\":{\"contentType\":\"application/json\"}}"
        } else {
          ""
        }
      },
      generation~,
    )
    assert_eq(differences, [])
  }
}
