///|
fn expect_invalid_input(text : String, location : String) -> Unit raise {
  try ignore(@accordprobe.compile(text)) catch {
    @accordprobe.Invalid(reason) =>
      assert_true(reason.contains(location), msg=reason)
  } noraise {
    _ => fail("expected rejection at " + location)
  }
}

///|
test "batch validation points to the original interaction before selection" {
  guard @accordprobe.parse_json(fixture()) is Object(root) else {
    fail("fixture")
  }
  for invalid_index in 0..<3 {
    let items : Array[Json] = []
    for i in 0..<3 {
      items.push({
        "description": Json("item-" + i.to_string()),
        "request": { "method": "GET", "path": "/" },
        "response": {
          "status": if i == invalid_index {
            Json::null()
          } else {
            Json(200)
          },
        },
      })
    }
    root["interactions"] = Json(items)
    expect_invalid_input(
      Json(root).stringify(),
      "/interactions/\{invalid_index}/response/status: expected an integer from 100 to 599",
    )
  }
  assert_eq(@accordprobe.compile(fixture()).count(), 1)
}

///|
test "validation paths distinguish nested fields and escape JSON Pointer tokens" {
  for
    (old, new, field) in [
      ("\"method\":\"GET\"", "\"method\":1", "request/method"),
      ("\"path\":\"/items/7\"", "\"path\":null", "request/path"),
      (
        "\"path\":", "\"query\":{\"a/b~\":[\"ok\",null]},\"path\":", "request/query/a~1b~0/1",
      ),
      ("\"status\":200,", "", "response/status"),
      (
        "\"status\":200", "\"status\":200,\"headers\":{\"CONTENT-type\":\"text/html\"}",
        "response/headers/CONTENT-type",
      ),
      (
        "\"method\":\"GET\"", "\"method\":\"POST\",\"body\":{},\"headers\":{\"Content-type\":\"text/plain\"}",
        "request/headers/Content-type",
      ),
      ("\"status\":200", "\"status\":200,\"a/b~\":true", "response/a~1b~0"),
      (
        "\"description\":", "\"providerStates\":[{\"name\":\"ok\"},{\"name\":\"bad\",\"params\":null}],\"description\":",
        "providerStates/1/params",
      ),
      (
        "\"match\":\"type\"", "\"match\":\"type\",\"min\":1.5", "response/matchingRules/body/$.id/matchers/0/min",
      ),
      ("\"$.id\"", "\"$.bad/key~\"", "response/matchingRules/body/$.bad~1key~0"),
      ("\"id\":7", "\"id\":1e129", "response/body/id"),
      ("\"tags\":[\"one\"]", "\"tags\":[\"one\",-0]", "response/body/tags/1"),
    ] {
    expect_invalid_input(
      fixture().replace_all(old~, new~),
      "/interactions/0/" + field + ":",
    )
  }
}

///|
fn nested_arrays(depth : Int32) -> String {
  String::from_array(Array::make(depth, '[')) +
  "0" +
  String::from_array(Array::make(depth, ']'))
}

///|
test "32-container budget counts mixed and empty containers but ignores quoted punctuation" {
  for depth in [31, 32, 33, 96] {
    for kind in [0, 1, 2] {
      let mut text = if kind == 0 { "{}" } else { "[]" }
      for i in 1..<depth {
        text = if kind == 0 || (kind == 2 && i % 2 == 0) {
          "{\"a\":" + text + ",\"b\":[],\"c\":\"[\\\"{]\\\\\"}"
        } else {
          "[" + text + ",{}]"
        }
      }
      try ignore(@accordprobe.parse_json(text)) catch {
        @accordprobe.Invalid(reason) => {
          assert_true(depth > 32)
          assert_true(reason.contains("nesting exceeds 32"))
        }
      } noraise {
        _ => assert_true(depth <= 32)
      }
    }
  }
}

///|
test "depth applies to metadata, extra response fields, reloading and retries" {
  let plan = @accordprobe.compile(fixture())
  for depth in [31, 32, 33, 96, 32] {
    let contract = fixture().replace_all(
      old="\"metadata\":{",
      new="\"metadata\":{\"extra\":" + nested_arrays(depth - 2) + ",",
    )
    if depth > 32 {
      expect_invalid_input(contract, "nesting exceeds 32")
    } else {
      let encoded = @accordprobe.compile(contract).encode()
      assert_eq(@accordprobe.compile(encoded).encode(), encoded)
    }
    let actual = "{\"id\":8,\"name\":\"item\",\"tags\":[\"one\"],\"extra\":" +
      nested_arrays(depth - 1) +
      "}"
    let session = @accordprobe.Session::new(plan)
    session.accept(Response(200, "", actual))
    if depth > 32 {
      assert_eq(session.exit_code(), 2)
      assert_true(
        session
        .report()
        .stringify()
        .contains("/interactions/0/response/body: JSON nesting exceeds 32"),
      )
    } else {
      assert_eq(session.exit_code(), 0)
    }
  }
}
