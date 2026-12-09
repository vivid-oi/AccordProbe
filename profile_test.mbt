///|
fn fixture() -> String {
  (
    #|{"consumer":{"name":"ui"},"provider":{"name":"api"},"metadata":{"pactSpecification":{"version":"3.0.0"}},"interactions":[{"description":"lookup","request":{"method":"GET","path":"/items/7"},"response":{"status":200,"body":{"id":7,"name":"item","tags":["one"]},"matchingRules":{"body":{"$.id":{"matchers":[{"match":"type"}]}}}}}]}
  )
}

///|
test "compiled contract round trips and accepts scalar type rule extra keys" {
  let c = @accordprobe.compile(fixture())
  assert_eq(c.count(), 1)
  assert_eq(@accordprobe.compile(c.encode()).encode(), c.encode())
  assert_eq(
    c
    .match_response(
      0, 200, "application/json", "{\"id\":123,\"name\":\"item\",\"tags\":[\"one\"],\"extra\":true}",
    )
    .length(),
    0,
  )
}

///|
test "differences identify status missing values arrays and scalar kinds" {
  let c = @accordprobe.compile(fixture())
  let errors = c.match_response(
    0, 404, "text/plain", "{\"id\":\"7\",\"tags\":[]}",
  )
  assert_eq(errors.map(e => e.path), [
    "/status", "/body/id", "/body/name", "/body/tags",
  ])
  assert_eq(
    c.match_response(
      0, 200, "application/json", "{\"id\":1,\"name\":\"item\",\"tags\":[\"two\"]}",
    )[0].path,
    "/body/tags/0",
  )
}

///|
test "unsupported semantics reject the complete contract and permit recovery" {
  for
    (old, new) in [
      ("3.0.0", "4.0.0"),
      ("GET", "POST"),
      ("type", "regex"),
      ("$.id", "$.*"),
      ("\"path\":", "\"query\":{},\"path\":"),
      ("\"status\":200", "\"status\":200,\"generators\":{}"),
      ("\"id\":7", "\"id\":7.5"),
    ] {
    assert_true(
      (Some(@accordprobe.compile(fixture().replace_all(old~, new~))) catch {
        _ => None
      })
      is None,
    )
  }
  assert_eq(@accordprobe.compile(fixture()).count(), 1)
}

///|
test "JSON rejects ambiguity malformed input precision loss and nesting budget" {
  for
    bad in [
      "{",
      "{\"a\":1,\"\\u0061\":2}",
      "9007199254740993",
      "1.0000000000000001",
      "1e0",
      String::from_array(Array::make(1000001, ' ')),
    ] {
    assert_true(
      (Some(@accordprobe.parse_json(bad)) catch { _ => None }) is None,
    )
  }
  assert_eq(
    @accordprobe.parse_json("-999999999999999"),
    Json(-999999999999999.0),
  )
  assert_true(
    (Some(
      @accordprobe.parse_json(
        "[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[0]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]",
      ),
    ) catch {
      _ => None
    })
    is None,
  )
}

///|
test "owned interaction mutation cannot alter the compiled plan" {
  let c = @accordprobe.compile(fixture())
  let saved = c.encode()
  guard c.interaction(0) is Object(i) else { fail("interaction") }
  i["description"] = Json("changed")
  assert_eq(c.encode(), saved)
  assert_true((Some(c.interaction(-1)) catch { _ => None }) is None)
  assert_true((Some(c.interaction(1)) catch { _ => None }) is None)
}

///|
test "empty objects headers pointer escaping and repeated output" {
  let c = @accordprobe.compile(
    fixture().replace_all(
      old="\"body\":{\"id\":7,\"name\":\"item\",\"tags\":[\"one\"]},\"matchingRules\":{\"body\":{\"$.id\":{\"matchers\":[{\"match\":\"type\"}]}}}",
      new="\"headers\":{\"Content-Type\":\"application/json\"},\"body\":{}",
    ),
  )
  assert_eq(c.match_response(0, 200, "application/json", "{}").length(), 0)
  assert_eq(
    c.match_response(0, 200, "application/json", "{\"x\":1}")[0].path,
    "/body",
  )
  assert_eq(
    c.match_response(0, 200, "text/plain", "{}")[0].path,
    "/headers/content-type",
  )
  let escaped = @accordprobe.compile(
    fixture().replace_all(
      old="\"body\":{\"id\":7,\"name\":\"item\",\"tags\":[\"one\"]},\"matchingRules\":{\"body\":{\"$.id\":{\"matchers\":[{\"match\":\"type\"}]}}}",
      new="\"body\":{\"a/b~c\":true}",
    ),
  )
  assert_eq(escaped.match_response(0, 200, "", "{}")[0].path, "/body/a~1b~0c")
  assert_eq(
    escaped.match_response(0, 200, "", "{}"),
    escaped.match_response(0, 200, "", "{}"),
  )
}
