///|
test "a declared JSON media type matches common UTF-8 header forms" {
  let plan = response_contract({
    "headers": { "CONTENT-TYPE": [" Application/JSON ; charset=\"UTF-8\" "] },
    "body": { "ready": true },
  })
  let reloaded = @accordprobe.compile(plan.encode())
  assert_eq(reloaded.encode(), plan.encode())
  for
    actual in [
      "application/json;charset=utf-8", "\tAPPLICATION/JSON ; charset = \"UTF-8\"\t",
    ] {
    assert_eq(reloaded.match_response(0, 200, actual, "{\"ready\":true}"), [])
  }
  for
    actual in [
      "", "application/json", "text/plain", "application/json; charset=utf-16", "application/json; charset=utf-8; charset=utf-8",
      "application/json, application/json", "application/json\r\n", "application/json; charset=\"utf-8",
      "application/json; other=utf-8",
    ] {
    assert_eq(
      reloaded
      .match_response(0, 200, actual, "{\"ready\":true}")
      .map(d => d.path),
      ["/headers/content-type"],
    )
  }
  assert_eq(
    reloaded.match_response(
      0, 200, "application/json; charset=utf-8", "{\"ready\":true}",
    ),
    [],
  )
}

///|
test "malformed or unsupported expected headers are rejected" {
  let unsupported : Array[Json] = [
    { "Content-Type": [], "content-type": "application/json" },
    { "Content-Type": "application/json", "cOnTeNt-TyPe": "application/json" },
    { "Content-Type": ["application/json", "application/json"] },
    { "Content-Type": "application/json; charset=utf-16" },
    { "Content-Type": "application/json; profile=x" },
    { "Content-Type": "application/json\u00a0" },
    { "Accept": "application/json" },
  ]
  for headers in unsupported {
    let response : Json = { "headers": headers }
    assert_true((Some(response_contract(response)) catch { _ => None }) is None)
  }
  let plan = response_contract({
    "headers": { "content-type": "application/json" },
  })
  assert_eq(
    plan.match_response(0, 200, "application/json; charset=utf-8", ""),
    [],
  )
}

///|
test "parameter names retain Pact verifier case while charset values fold" {
  for name in ["charset", "Charset"] {
    let expected : Json = {
      "headers": { "Content-Type": "application/json; " + name + "=utf-8" },
    }
    for other in ["charset", "Charset"] {
      let value = "application/json; " + other + "=UTF-8"
      let actual : Json = { "headers": { "content-type": value } }
      let plan = response_contract({
        "headers": { "Content-Type": "application/json; " + name + "=utf-8" },
      })
      assert_eq(
        plan.match_response(0, 200, value, "").is_empty(),
        name == other,
      )
      assert_eq(
        @accordprobe.match_part(
          ResponsePart,
          expected.stringify(),
          actual.stringify(),
        ).is_empty(),
        name == other,
      )
    }
  }
}

///|
test "media parameters cannot bypass duplicate validation by changing case" {
  let a : Json = { "headers": { "Content-Type": "application/json" } }
  let b : Json = {
    "headers": {
      "Content-Type": "application/json; charset=utf-8; Charset=ascii",
    },
  }
  assert_true(
    (Some(@accordprobe.match_part(ResponsePart, a.stringify(), b.stringify())) catch {
      _ => None
    })
    is None,
  )
}
