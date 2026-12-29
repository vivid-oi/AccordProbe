///|
/// Three requests for one user, told apart by provider state alone.
fn shared_description() -> String {
  (
    #|{"consumer":{"name":"ui"},"provider":{"name":"api"},"metadata":{"pactSpecification":{"version":"3.0.0"}},"interactions":[
    #|{"description":"get user","providerStates":[{"name":"exists","params":{"id":1}}],"request":{"method":"GET","path":"/users/1"},"response":{"status":200,"body":{"id":1},"generators":{"body":{"$.id":{"type":"RandomInt"}}}}},
    #|{"description":"get user","providerStates":[{"name":"exists","params":{"id":2}}],"request":{"method":"GET","path":"/users/2"},"response":{"status":200}},
    #|{"description":"get user","request":{"method":"GET","path":"/users/3"},"response":{"status":404}},
    #|{"description":"health","providerStates":[{"name":"exists"}],"request":{"method":"GET","path":"/health"},"response":{"status":204}}]}
  )
}

///|
test "one description may cover several provider states" {
  let plan = @accordprobe.compile(shared_description())
  assert_eq(plan.count(), 4)
  let selected = plan.select(["get user"])
  assert_eq(selected.count(), 3)
  let session = @accordprobe.Session::new(selected)
  for status in [200, 500, 404] {
    if session.action() is Setup(_, _) {
      session.accept(Ack)
    }
    session.accept(Response(status, "", "{\"id\":1}"))
    if session.action() is Cleanup(_, _) {
      session.accept(Ack)
    }
  }
  guard session.report()
    is [
      { "provider_states": ["exists"], "mismatches": [], .. },
      { "provider_states": ["exists"], "mismatches": [_], .. },
      { "provider_states": [], "mismatches": [], .. },
    ] else {
    fail("report")
  }
  let xml = session.junit()
  for
    name in [
      "name=\"get user (given exists)\"/>", "name=\"get user (given exists) #2\">",
      "name=\"get user (no provider state)\"/>",
    ] {
    assert_true(xml.contains(name), msg=name)
  }
}

///|
test "repeating both description and provider states is rejected" {
  let source = shared_description()
  for
    (old, new) in [
      ("{\"id\":2}", "{\"id\":1}"),
      (
        "\"description\":\"health\",\"providerStates\":[{\"name\":\"exists\"}]",
        "\"description\":\"get user\",\"providerStates\":[]",
      ),
      ("health", ""),
    ] {
    assert_true(source.contains(old))
    try @accordprobe.compile(source.replace_all(old~, new~)) catch {
      @accordprobe.Invalid(reason) =>
        assert_true(reason.contains("/description: "), msg=reason)
    } noraise {
      _ => fail("accepted: " + new)
    }
  }
}

///|
test "response generators never change the expected provider response" {
  let request =
    #|{"method":"GET","path":"/"}
  let response =
    #|{"status":200,"headers":{"X-Id":"1"},"body":{"id":7},"generators":{"status":{"type":"RandomInt","min":300,"max":300},"header":{"X-Id":{"type":"RandomInt","min":9,"max":9}},"body":{"$.id":{"type":"RandomInt","min":9,"max":9}}}}
  let plan = @accordprobe.prepare_exchange(request, response)
  assert_eq(plan.check(200, { "x-id": "1" }, b"{\"id\":7}"), [])
  assert_eq(plan.check(300, { "x-id": "9" }, b"{\"id\":9}").map(m => m.path), [
    "/header/x-id/0", "/status", "/body/id",
  ])
  let malformed = response.replace_all(
    old="\"generators\":{",
    new="\"generators\":5,\"x\":{",
  )
  assert_true(
    (Some(@accordprobe.prepare_exchange(request, malformed)) catch {
      _ => None
    })
    is None,
  )
}
