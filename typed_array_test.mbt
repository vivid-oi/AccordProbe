///|
fn bounded_array(min : Int32, max : Int32) -> @accordprobe.Contract raise {
  response_contract({
    "body": { "items": [{ "id": 1, "active": true }], "page": 1 },
    "matchingRules": {
      "body": {
        "$.items": { "matchers": [{ "match": "type", "min": min, "max": max }] },
        "$.items[*]": { "matchers": [{ "match": "type" }] },
      },
    },
  })
}

///|
test "typed array checks inclusive bounds and each record" {
  let c = bounded_array(1, 2)
  let valid = [
    "{\"items\":[{\"active\":false,\"id\":2}],\"page\":1}", "{\"items\":[{\"id\":2,\"active\":true},{\"id\":3,\"active\":false,\"extra\":null}],\"page\":1}",
  ]
  for body in valid {
    assert_eq(c.match_response(0, 200, "", body), [])
    assert_eq(
      @accordprobe.compile(c.encode()).match_response(0, 200, "", body),
      [],
    )
  }
  let below = c.match_response(0, 200, "", "{\"items\":[],\"page\":1}")
  assert_eq(below.map(d => d.path), ["/body/items"])
  let bad = "{\"items\":[{\"id\":2,\"active\":false},{\"id\":\"3\"},false],\"page\":2}"
  let diffs = c.match_response(0, 200, "", bad)
  assert_eq(diffs.map(d => d.path), [
    "/body/items", "/body/items/1/active", "/body/items/1/id", "/body/items/2", "/body/page",
  ])
  assert_eq(c.match_response(0, 200, "", bad), diffs)
  assert_eq(
    c.match_response(0, 200, "", "{\"items\":{},\"page\":1}").map(d => d.path),
    ["/body/items"],
  )
  assert_eq(c.match_response(0, 200, "", valid[0]), [])
}

///|
test "typed array rejects invalid bounds and allows nested or overlapping rules" {
  assert_true((Some(bounded_array(2, 1)) catch { _ => None }) is None)
  assert_true((Some(bounded_array(-1, 2)) catch { _ => None }) is None)
  for example in [Json([1, 2]), Json([Json::empty_object()]), Json([[1]])] {
    let response : Json = {
      "body": example,
      "matchingRules": {
        "body": { "$": { "matchers": [{ "match": "type" }] } },
      },
    }
    assert_true(
      (Some(response_contract(response)) catch { _ => None }) is Some(_),
    )
  }
  let overlapping : Json = {
    "body": [1],
    "matchingRules": {
      "body": {
        "$": { "matchers": [{ "match": "type" }] },
        "$[0]": { "matchers": [{ "match": "type" }] },
      },
    },
  }
  assert_true(
    (Some(response_contract(overlapping)) catch { _ => None }) is Some(_),
  )
}

///|
test "repeated records cannot amplify matching work beyond the field budget" {
  let plan = bounded_array(0, 100000)
  let body : Json = {
    "items": Json(Array::make(50001, Json::empty_object())),
    "page": 1,
  }
  assert_true(
    (Some(plan.match_response(0, 200, "", body.stringify())) catch {
      _ => None
    })
    is None,
  )
  assert_eq(plan.match_response(0, 200, "", "{\"items\":[],\"page\":1}"), [])
}
