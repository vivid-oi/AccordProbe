///|
test "cascade uses typed arrays, exact overrides, OR alternatives and AND conjunction" {
  let c = response_contract({
    "body": {
      "orders": [{ "a.b": "test", "qty": 1 }, { "a.b": "paid", "qty": 2 }],
    },
    "matchingRules": {
      "body": {
        "$.orders": { "matchers": [{ "match": "type", "min": 2 }] },
        "$.orders[*].*": { "matchers": [{ "match": "type" }] },
        "$.orders[*]['a.b']": {
          "combine": "OR",
          "matchers": [
            { "match": "regex", "regex": "(?i)^paid$" },
            { "match": "regex", "regex": "^ORD-(\\d{2}){2}$" },
          ],
        },
        "$.orders[0]['a.b']": {
          "combine": "AND",
          "matchers": [
            { "match": "regex", "regex": "^\\w+\\s\\d+$" },
            { "match": "include", "value": "ref" },
          ],
        },
        "$.orders[1].qty": { "matchers": [{ "match": "equality" }] },
      },
    },
  })
  let ok =
    #|{"orders":[{"a.b":"ref 42","qty":7},{"a.b":"PAID","qty":2},{"a.b":"ORD-1024","qty":20}]}
  assert_eq(c.match_response(0, 200, "", ok), [])
  let bad = ok
    .replace_all(old="ref", new="bad")
    .replace_all(old="PAID", new="PAID!")
    .replace_all(old=":2}", new=":5}")
  assert_eq(c.match_response(0, 200, "", bad).map(d => d.path), [
    "/body/orders/0/a.b", "/body/orders/1/a.b", "/body/orders/1/qty",
  ])
  assert_eq(@accordprobe.compile(c.encode()).match_response(0, 200, "", ok), [])
}

///|
test "bad second alternative cannot hide behind a passing first branch" {
  expect_invalid_input(
    fixture().replace_all(
      old="\"matchers\":[{\"match\":\"type\"}]",
      new="\"combine\":\"OR\",\"matchers\":[{\"match\":\"type\"},{\"match\":\"regex\",\"regex\":\"(\"}]",
    ),
    "/matchingRules/body/$.id/matchers/1/regex",
  )
}

///|
test "XML checks expanded names, attributes, repeated text and rejects DTD" {
  fn part(s : String) -> String {
    let j : Json = {
      "headers": { "content-type": "application/xml" },
      "body": s,
    }
    j.stringify()
  }
  let e = part("<order xmlns='urn:test' id='1'><item>tea</item></order>")
  let a = part(
    "<t:order xmlns:t='urn:test' id='1'><t:item>tea</t:item></t:order>",
  )
  assert_eq(@accordprobe.match_part(ResponsePart, e, a), [])
  assert_false(
    @accordprobe.match_part(
      ResponsePart,
      e,
      a.replace_all(old="tea", new="coffee"),
    ).is_empty(),
  )
  assert_true(
    (Some(
      @accordprobe.match_part(ResponsePart, e, part("<!DOCTYPE order><order/>")),
    ) catch {
      _ => None
    })
    is None,
  )
}

///|
test "a field wildcard also checks additional keys with escaped paths" {
  let plan = response_contract({
    "body": { "labels": { "primary": "tea" } },
    "matchingRules": {
      "body": { "$.labels.*": { "matchers": [{ "match": "type" }] } },
    },
  })
  let bad =
    #|{"labels":{"primary":"tea","a/b~":42}}
  assert_eq(plan.match_response(0, 200, "", bad).map(m => m.path), [
    "/body/labels/a~1b~0",
  ])
  assert_eq(
    plan.match_response(0, 200, "", bad.replace_all(old="42", new="\"ok\"")),
    [],
  )
}
