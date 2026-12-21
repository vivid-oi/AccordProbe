///|
test "binary limits are inclusive and independent of previous outcomes" {
  for n in [999999, 1000000, 1000001, 1000000] {
    let data = Bytes::make(n, b'\x00')
    try @accordprobe.match_binary(data, data) catch {
      @accordprobe.Invalid(message) => {
        assert_eq(n, 1000001)
        assert_true(message.contains("/body"))
      }
    } noraise {
      result => {
        assert_true(n <= 1000000)
        assert_eq(result, [])
      }
    }
  }
}

///|
test "compiled matcher identity survives literal dotted names, pointers and shuffled object keys" {
  let keys = ["a.b", "a/b", "a~b", "0", "a[b]", "茶"]
  for key in keys {
    let body : Map[String, Json] = Map([(key, Json(1)), ("stable", Json(2))])
    let path = "$['" + key + "']"
    let rule : Json = { "matchers": [{ "match": "integer" }] }
    let rules : Map[String, Json] = Map([(path, rule)])
    let plan = response_contract({
      "body": Json(body),
      "matchingRules": { "body": Json(rules) },
    })
    let loaded = @accordprobe.compile(plan.encode())
    assert_eq(loaded.encode(), plan.encode())
    for i in 0..<32 {
      let fields : Map[String, Json] = Map([("stable", Json(2)), (key, Json(i))])
      assert_eq(loaded.match_response(0, 200, "", Json(fields).stringify()), [])
      fields[key] = Json(i.to_string())
      let bad = loaded.match_response(0, 200, "", Json(fields).stringify())
      assert_eq(bad.map(d => d.path), [
        "/body/" +
        key.replace_all(old="~", new="~0").replace_all(old="/", new="~1"),
      ])
    }
  }
}

///|
test "expanded exchange preserves absent null and numeric zero across the byte boundary" {
  for
    (declared, wire) in [
      ("null", b"null"),
      ("0", b"0"),
      ("false", b"false"),
      ("\"\"", b"\"\""),
    ] {
    let plan = @accordprobe.prepare_exchange(
      "{\"method\":\"GET\",\"path\":\"/\"}",
      "{\"status\":200,\"body\":" + declared + "}",
    )
    assert_eq(plan.check(200, Map([]), wire), [])
    assert_eq(plan.check(200, Map([]), b"")[0].path, "/body")
    assert_eq(plan.check(200, Map([]), wire), [])
  }
}
