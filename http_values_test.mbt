///|
test "header line folding respects quoted delimiters, link URIs and cookie dates" {
  let expected =
    #|{"headers":{"Accept":["application/json; profile=\"A,B;C\"","text/plain"],"Link":["<a,b>; rel=next","<c>"],"Set-Cookie":"id=7; Expires=Tue, 01 Jan 2030 00:00:00 GMT"}}
  let actual =
    #|{"headers":{"ACCEPT":"application/json;profile=\"A,B;C\", text/plain","link":"<a,b>; rel=next,<c>","set-cookie":"id=7; Expires=Tue, 01 Jan 2030 00:00:00 GMT"}}
  assert_eq(@accordprobe.match_part(ResponsePart, expected, actual), [])
  assert_false(
    @accordprobe.match_part(
      ResponsePart,
      expected,
      actual.replace_all(old="A,B", new="a,b"),
    ).is_empty(),
  )
  assert_true(
    (Some(
      @accordprobe.match_part(
        ResponsePart,
        expected,
        actual.replace_all(old="<c>", new="<c"),
      ),
    ) catch {
      _ => None
    })
    is None,
  )
}

///|
test "query repeated values and list bounds honor exact index precedence" {
  let expected =
    #|{"query":{"tag":["a","key"]},"matchingRules":{"query":{"tag":{"matchers":[{"match":"type","min":2,"max":3}]},"tag[*]":{"matchers":[{"match":"regex","regex":"^[a-z]+$"}]},"tag[1]":{"matchers":[{"match":"equality"}]}}}}
  let actual =
    #|{"query":{"tag":["tea","key","ice"]}}
  assert_eq(@accordprobe.match_part(Request, expected, actual), [])
  for (old, new, index) in [("key", "other", 1), ("ice", "7", 2)] {
    let errors = @accordprobe.match_part(
      Request,
      expected,
      actual.replace_all(old~, new~),
    )
    assert_eq(errors[0].path, "/query/tag/" + index.to_string())
  }
}

///|
test "header rules see whole text except in list headers, parameter values retain case" {
  let expected =
    #|{"headers":{"Via":"a, b","Content-Type":"multipart/form-data; boundary=Ax"},"matchingRules":{"header":{"Via":{"matchers":[{"match":"regex","regex":"^a, b$"}]}}}}
  let actual =
    #|{"headers":{"via":["a","b"],"content-type":"multipart/form-data; boundary=ax"}}
  assert_eq(
    @accordprobe.match_part(ResponsePart, expected, actual).map(d => d.path),
    ["/header/content-type/0"],
  )
}

///|
fn header_paths(
  name : String,
  expected : String,
  actual : String,
  rule : Json?,
) -> Array[String] raise {
  let example : Map[String, Json] = {
    "headers": Json(Map([(name, Json(expected))])),
  }
  if rule is Some(r) {
    let group : Json = { "matchers": [r] }
    example["matchingRules"] = { "header": Json(Map([(name, group)])) }
  }
  let received : Json = { "headers": Json(Map([(name, Json(actual))])) }
  @accordprobe.match_part(
    ResponsePart,
    Json(example).stringify(),
    received.stringify(),
  ).map(d => d.path)
}

///|
test "list whitespace and empty items carry no meaning outside quoted text" {
  for
    (name, expected, actual, same) in [
      ("X-Tags", "a, b", "a,b", true),
      ("X-Tags", "a,b", "a ,  b", true),
      ("X-Tags", "a,,b", "a, b,", true),
      ("X-Tags", "a, b", "b, a", false),
      ("X-Tags", "a", "a, b", false),
      ("X-Tags", "Ab", "ab", false),
      ("X-Tags", "a b", "a  b", false),
      ("X-Tags", "\"a,b\"", "\"a, b\"", false),
      ("X-Tags", "\"a\\\",b\",c", "\"a\\\",b\", c", true),
      ("X-Tags", "5\" a,b", "5\" a, b", false),
      ("ETag", "\"v1\"", "\"v1\"", true),
      (
        "Expires", "Wed, 21 Oct 2037 07:28:00 GMT", "Wed,21 Oct 2037 07:28:00 GMT",
        false,
      ),
      ("Set-Cookie", "a=1, b=2", "a=1,b=2", false),
    ] {
    assert_eq(header_paths(name, expected, actual, None).is_empty(), same)
  }
}

///|
test "rules on a list header apply to every item" {
  let word : Json = { "match": "regex", "regex": "[a-z-]+" }
  let pair : Json = { "match": "regex", "regex": "[a-z-]+, [a-z-]+" }
  for
    (name, actual, rule, paths) in [
      ("Cache-Control", "no-store, private", word, []),
      ("Cache-Control", "no-store", word, []),
      ("Cache-Control", "no-store, private, x", word, []),
      (
        "Cache-Control",
        "no-store, max-age=5",
        word,
        ["/header/cache-control/1"],
      ),
      ("Vary", "a, b", pair, ["/header/vary/0", "/header/vary/1"]),
      ("X-Tags", "a, b", pair, []),
      ("X-Tags", "a, b", word, ["/header/x-tags"]),
      ("X-Tags", "a,b", pair, ["/header/x-tags"]),
      ("Vary", "origin,accept", { "match": "equality" }, []),
      ("Vary", "origin", { "match": "equality" }, ["/header/vary"]),
      ("Vary", "accept", { "match": "type" }, []),
    ] {
    assert_eq(header_paths(name, "origin, accept", actual, Some(rule)), paths)
  }
}
