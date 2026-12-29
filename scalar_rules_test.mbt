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
test "regex covers the whole scalar and treats dot as excluding line feed" {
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
      0, 200, "", "{\"sku\":\"ORD-456\",\"label\":\"paid\",\"pair\":\"a茶z\"}",
    ),
    [],
  )
  assert_eq(
    plan
    .match_response(
      0, 200, "", "{\"sku\":\"xORD-456\",\"label\":\"unpaid\",\"pair\":\"a\\nz\"}",
    )
    .map(m => m.path),
    ["/body/label", "/body/pair", "/body/sku"],
  )
}

///|
test "a partial regex match is a mismatch in bodies and headers" {
  for
    (pattern, yes, no) in [
      ("paid|open", ["paid", "open"], ["unpaid", "opened", "paid\n"]),
      ("a|ab", ["a", "ab"], ["abb", "b"]),
      ("\\d+|\\d+[.]\\d+", ["12", "1.5"], ["1.", "x1", "1.5x"]),
      ("a*?", ["", "aaa"], ["ab"]),
      ("(?i)ok|okay", ["OK", "OKAY"], ["okays"]),
      ("(?m)^a$", ["a"], ["a\nb"]),
    ] {
    let rule : Json = { "matchers": [{ "match": "regex", "regex": pattern }] }
    let body : Json = {
      "body": yes[0],
      "matchingRules": { "body": { "$": rule } },
    }
    let header : Json = {
      "headers": { "x-id": yes[0] },
      "matchingRules": { "header": { "x-id": rule } },
    }
    let check = (value : String) => {
      let part : Json = { "body": value, "headers": { "X-Id": value } }
      (
        @accordprobe.match_part(
          ResponsePart,
          body.stringify(),
          part.stringify(),
        ).is_empty(),
        @accordprobe.match_part(
          ResponsePart,
          header.stringify(),
          part.stringify(),
        ).is_empty(),
      )
    }
    for value in yes {
      assert_eq(check(value), (true, true), msg=pattern + " on " + value)
    }
    for value in no {
      // Surrounding whitespace is not part of a header value.
      let trimmed = value.trim().to_owned()
      assert_eq(
        check(value),
        (false, yes.contains(trimmed)),
        msg=pattern + " on " + value,
      )
    }
  }
}

///|
test "regex repeats groups that contain alternatives and optional parts" {
  for
    (pattern, yes, no) in [
      ("^\\d+(\\.\\d{1,2})?$", ["100", "100.01", "1.5"], ["1.", "1.555"]),
      ("x(a|b)+", ["xa", "xabab"], ["x", "xabc"]),
      ("(Mon|Tue)(, (Mon|Tue))?", ["Mon", "Mon, Tue"], ["Mon, "]),
      ("(\\+\\d{1,2} )?\\d{3}", ["123", "+86 123"], ["+123"]),
      ("((a|b)-){2}c", ["a-b-c"], ["a-c", "a-b-a-c"]),
      ("a(b|c)?d?", ["a", "ad", "acd"], ["abcd"]),
      (
        "(25[0-5]|1?\\d?\\d)(\\.(25[0-5]|1?\\d?\\d)){3}",
        ["192.168.1.1"],
        ["192.168.1", "192.168.1.1.1"],
      ),
      ("(\\w+)( \\1)?", ["ab", "ab ab"], ["ab cd"]),
    ] {
    let plan = response_contract({
      "body": yes[0],
      "matchingRules": {
        "body": {
          "$": { "matchers": [{ "match": "regex", "regex": pattern }] },
        },
      },
    })
    for text in yes + no {
      assert_eq(
        plan.match_response(0, 200, "", Json(text).stringify()).is_empty(),
        yes.contains(text),
        msg=pattern + " on " + text,
      )
    }
  }
}

///|
test "regex compilation rejects malformed and unsupported forms" {
  for
    pattern in [
      "(",
      "\\1",
      "(?=a",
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

///|
test "assertions, flags and capture references constrain provider strings" {
  for
    (pattern, yes, no) in [
      ("^(?=ab)a.", "ab", "ac"),
      ("^(?!bad).+", "ok", "bad"),
      (".(?<=a)b", "ab", "bb"),
      (".(?<!x)b", "ab", "xb"),
      ("^([a-z]+)-\\1$", "xy-xy", "xy-xx"),
      ("(?s)^a.b$", "a\nb", "ab"),
      ("(?m)a$\\n^b", "a\nb", "ab"),
    ] {
    let example : Json = {
      "body": yes,
      "matchingRules": {
        "body": {
          "$": { "matchers": [{ "match": "regex", "regex": pattern }] },
        },
      },
    }
    let plan = response_contract(example)
    assert_true(
      plan.match_response(0, 200, "", Json(yes).stringify()).is_empty(),
      msg=pattern,
    )
    assert_false(
      plan.match_response(0, 200, "", Json(no).stringify()).is_empty(),
      msg=pattern,
    )
  }
}
