///|
fn verdict(expected : Json, actual : Json, rules : Json) -> Array[String] raise {
  @accordprobe.match_part(
    ResponsePart,
    Json({ "body": expected, "matchingRules": Json({ "body": rules }) }).stringify(),
    Json({ "body": actual }).stringify(),
  ).map(d => d.path)
}

///|
test "an empty object example accepts any object but no other type" {
  let free : Json = Json::empty_object()
  assert_eq(verdict({ "a": {} }, { "a": { "b": 1 } }, free), [])
  assert_eq(verdict({ "a": [{}] }, { "a": [{ "b": 1 }] }, free), [])
  for wrong in ([null, [], 1, "x"] : Array[Json]) {
    assert_eq(verdict({ "a": {} }, { "a": wrong }, free), ["/body/a"])
  }
  assert_eq(verdict({ "a": {} }, {}, free), ["/body/a"])
  assert_eq(verdict({ "a": [] }, { "a": [1] }, free), ["/body/a"])
  // Requests stay closed, because an extra field changes what is sent.
  assert_eq(
    @accordprobe.match_part(Request, "{\"body\":{}}", "{\"body\":{\"b\":1}}").map(d => {
        d.path
      },
    ),
    ["/body"],
  )
}

///|
test "equality covers the whole value and overrides nested rules" {
  let equal : Json = { "matchers": [{ "match": "equality" }] }
  let typed : Json = { "matchers": [{ "match": "type" }] }
  for
    (expected, actual, rules, paths) in (
      [
        ({ "a": { "b": 1 } }, { "a": { "b": 1 }, "z": 0 }, { "$.a": equal }, []),
        (
          { "a": { "b": 1 } },
          { "a": { "b": 1, "c": 2 } },
          { "$.a": equal },
          ["/body/a/c"],
        ),
        ({ "a": {} }, { "a": { "c": 2 } }, { "$.a": equal }, ["/body/a"]),
        (
          { "a": [{ "b": 1 }] },
          { "a": [{ "b": 1, "c": 2 }] },
          { "$.a": equal },
          ["/body/a/0/c"],
        ),
        (
          { "a": { "b": 1 } },
          { "a": { "b": 5 } },
          { "$": equal, "$.a.b": typed },
          ["/body/a/b"],
        ),
        (
          { "a": { "b": 1 }, "n": 1 },
          { "a": { "b": 1, "c": 2 }, "n": 9 },
          { "$": typed, "$.a": equal },
          ["/body/a/c"],
        ),
        (
          { "a": { "b": 1 } },
          { "a": { "b": 1 } },
          {
            "$.a": {
              "combine": "OR",
              "matchers": [{ "match": "null" }, { "match": "equality" }],
            },
          },
          [],
        ),
        (
          { "a": { "b": 1 } },
          { "a": { "b": 1, "c": 2 } },
          {
            "$.a": {
              "combine": "OR",
              "matchers": [{ "match": "null" }, { "match": "equality" }],
            },
          },
          ["/body/a"],
        ),
        (
          { "a": { "b": 1 } },
          { "a": { "b": 2, "c": 2 } },
          {
            "$.a": {
              "combine": "OR",
              "matchers": [{ "match": "equality" }, { "match": "type" }],
            },
          },
          [],
        ),
      ] : Array[(Json, Json, Json, Array[String])]) {
    assert_eq(verdict(expected, actual, rules), paths)
  }
}
