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

///|
async test "bad first middle or last exchange blocks all sends and identifies the interaction" {
  for bad in 0..<3 {
    let items : Array[Json] = []
    for j in 0..<3 {
      items.push({
        "description": j.to_string(),
        "request": {
          "method": "GET",
          "path": if j == bad {
            "//bad"
          } else {
            "/"
          },
        },
        "response": { "status": 200 },
      })
    }
    let doc : Json = {
      "consumer": { "name": "a" },
      "provider": { "name": "b" },
      "metadata": { "pactSpecification": { "version": "3.0.0" } },
      "interactions": Json(items),
    }
    let mut sent = 0
    try
      ignore(
        @accordprobe.verify_provider(doc.stringify(), _ => {
          sent += 1
          []
        }),
      )
    catch {
      @accordprobe.Invalid(reason) =>
        assert_true(reason.contains("/interactions/\{bad}/request/path"))
    } noraise {
      _ => fail("invalid path accepted")
    }
    assert_eq(sent, 0)
  }
}

///|
async test "interactions sharing a description run under their own states" {
  let source =
    #|{"consumer":{"name":"c"},"provider":{"name":"p"},"metadata":{"pactSpecification":{"version":"3.0.0"}},"interactions":[{"description":"get user","providerStates":[{"name":"exists"}],"request":{"method":"GET","path":"/1"},"response":{"status":200,"generators":{"body":{}}}},{"description":"get user","providerStates":[{"name":"missing"}],"request":{"method":"GET","path":"/2"},"response":{"status":404}}]}
  let log = []
  let result = @accordprobe.verify_provider(
    source,
    plan => {
      log.push(plan.target)
      plan.check(200, Map([]), b"")
    },
    hook=(name, _, setup) => {
      if setup {
        log.push(name)
      }
      ""
    },
  )
  assert_eq(log, ["exists", "/1", "missing", "/2"])
  assert_eq(result.code, 1)
  assert_true(
    result.report()
    is {
      "interactions": [
        { "provider_states": ["exists"], "mismatches": [], .. },
        { "provider_states": ["missing"], "mismatches": [_], .. },
      ],
      ..
    },
  )
  assert_true(result.junit().contains("name=\"get user (given missing)\">"))
  let repeated = source.replace_all(old="missing", new="exists")
  let mut sent = false
  try
    ignore(
      @accordprobe.verify_provider(
        repeated,
        _ => {
          sent = true
          []
        },
        hook=(_, _, _) => "",
      ),
    )
  catch {
    @accordprobe.Invalid(reason) =>
      assert_true(reason.contains("/interactions/1/description"))
  } noraise {
    _ => fail("repeated interaction accepted")
  }
  assert_false(sent)
}
