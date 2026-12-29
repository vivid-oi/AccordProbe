///|
test "exact nested paths and array indices match only selected scalars" {
  let response : Json = {
    "body": {
      "orders": [{ "id": 7, "active": true }, { "id": 8, "active": false }],
    },
    "matchingRules": {
      "body": {
        "$.orders[0].id": { "matchers": [{ "match": "type" }] },
        "$.orders[1].active": { "matchers": [{ "match": "type" }] },
      },
    },
  }
  let plan = response_contract(response)
  assert_eq(
    plan
    .match_response(
      0, 200, "", "{\"orders\":[{\"id\":99,\"active\":true},{\"id\":8,\"active\":true}]}",
    )
    .length(),
    0,
  )
  let diffs = plan.match_response(
    0, 200, "", "{\"orders\":[{\"id\":\"99\",\"active\":false},{\"id\":9,\"active\":\"yes\"}]}",
  )
  assert_eq(diffs.map(d => d.path), [
    "/body/orders/0/active", "/body/orders/0/id", "/body/orders/1/active", "/body/orders/1/id",
  ])
}

///|
test "root scalar type rule and sibling literal behavior remain distinct" {
  let plan = response_contract({
    "body": "example",
    "matchingRules": { "body": { "$": { "matchers": [{ "match": "type" }] } } },
  })
  assert_eq(plan.match_response(0, 200, "", "\"changed\"").length(), 0)
  assert_eq(plan.match_response(0, 200, "", "7")[0].path, "/body")
}

///|
test "malformed ambiguous composite and absent matcher targets reject whole plan" {
  for
    path in [
      "", "orders", "$..id", "$.orders[-1].id", "$.orders[00].id", "$.orders[0.0].id",
      "$.orders[999999999999999999999].id", "$.orders[0", "$.orders[1].id", "$.orders[0].missing",
      "$.orders.0.id", "$.orders[**]", "$.orders[0].id.*", "$['orders]",
    ] {
    let group : Json = { "matchers": [{ "match": "type" }] }
    let rules : Map[String, Json] = Map([(path, group)])
    let response : Json = {
      "body": { "orders": [{ "id": 7 }] },
      "matchingRules": { "body": Json(rules) },
    }
    assert_true((Some(response_contract(response)) catch { _ => None }) is None)
  }
  assert_eq(@accordprobe.compile(fixture()).count(), 1)
}

///|
test "a field path never relaxes the elements of an array root" {
  for
    (path, passes) in [
      ("$.price", false),
      ("$[0].price", true),
      ("$[*].price", true),
    ] {
    let rules : Json = Json(
      Map([(path, Json({ "matchers": [{ "match": "type" }] }))]),
    )
    let plan = response_contract({
      "body": [{ "price": 500 }],
      "matchingRules": { "body": rules },
    })
    assert_eq(
      plan.match_response(0, 200, "", "[{\"price\":500}]"),
      [],
      msg=path,
    )
    assert_eq(
      plan.match_response(0, 200, "", "[{\"price\":7}]").is_empty(),
      passes,
      msg=path,
    )
  }
}
