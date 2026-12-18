///|
test "decimal spelling round trips and numeric equality is exact" {
  let response = @accordprobe.parse_json(
    "{\"body\":{\"price\":1.0000000000000001,\"quantity\":1,\"exponent\":1.50e+2}}",
  )
  let plan = response_contract(response)
  let encoded = plan.encode()
  assert_true(encoded.contains("1.0000000000000001"))
  assert_true(encoded.contains("1.50e+2"))
  let roundtrip = @accordprobe.compile(encoded)
  assert_eq(roundtrip.encode(), encoded)
  assert_eq(
    roundtrip.match_response(
      0, 200, "", "{\"price\":1.00000000000000010,\"quantity\":1,\"exponent\":150.00}",
    ),
    [],
  )
  assert_eq(
    roundtrip
    .match_response(
      0, 200, "", "{\"price\":1.0000000000000002,\"quantity\":1.0,\"exponent\":150.00}",
    )
    .map(m => m.path),
    ["/body/price", "/body/quantity"],
  )
  assert_eq(
    roundtrip.match_response(
      0, 200, "", "{\"price\":1.0000000000000001,\"quantity\":1,\"exponent\":150.00}",
    ),
    [],
  )
}

///|
test "numeric rules distinguish token kind from mathematical value and strings" {
  let plan = response_contract({
    "body": { "price": 1.25, "quantity": 1, "tax": 0 },
    "matchingRules": {
      "body": {
        "$.price": { "matchers": [{ "match": "decimal" }] },
        "$.quantity": { "matchers": [{ "match": "integer" }] },
        "$.tax": { "matchers": [{ "match": "number" }] },
      },
    },
  })
  for
    body in [
      "{\"price\":2.0,\"quantity\":4,\"tax\":0.50}", "{\"price\":2e0,\"quantity\":4,\"tax\":0}",
    ] {
    assert_eq(plan.match_response(0, 200, "", body), [])
  }
  assert_eq(
    plan
    .match_response(0, 200, "", "{\"price\":2,\"quantity\":4.0,\"tax\":\"0\"}")
    .map(m => m.path),
    ["/body/price", "/body/quantity", "/body/tax"],
  )
}

///|
test "regex searches, honors anchors and treats dot as excluding line feed" {
  let plan = response_contract({
    "body": { "sku": "ORD-123", "label": "ready", "pair": "axz" },
    "matchingRules": {
      "body": {
        "$.sku": {
          "matchers": [{ "match": "regex", "regex": "^ORD-[0-9]{3}$" }],
        },
        "$.label": { "matchers": [{ "match": "regex", "regex": "ready|paid" }] },
        "$.pair": { "matchers": [{ "match": "regex", "regex": "^a.z$" }] },
      },
    },
  })
  assert_eq(
    plan.match_response(
      0, 200, "", "{\"sku\":\"ORD-456\",\"label\":\"already done\",\"pair\":\"a茶z\"}",
    ),
    [],
  )
  assert_eq(
    plan
    .match_response(
      0, 200, "", "{\"sku\":\"xORD-456\",\"label\":true,\"pair\":\"a\\nz\"}",
    )
    .map(m => m.path),
    ["/body/label", "/body/pair", "/body/sku"],
  )
}

///|
test "regex compilation rejects malformed and unsupported forms" {
  for
    pattern in [
      "(",
      "\\1",
      "(?=a)",
      "((a{32}){32}){32}",
      "[[a]]",
      "[a&&b]",
      "a{65}",
      "a{9999999999}",
      String::from_array(Array::make(513, 'a')),
    ] {
    let response : Json = {
      "body": "a",
      "matchingRules": {
        "body": {
          "$": { "matchers": [{ "match": "regex", "regex": pattern }] },
        },
      },
    }
    assert_true((Some(response_contract(response)) catch { _ => None }) is None)
  }
  assert_eq(@accordprobe.compile(fixture()).count(), 1)
}
