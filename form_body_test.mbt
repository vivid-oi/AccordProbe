///|
fn form_result(
  expected : String,
  actual : String,
  rules : Json,
) -> Array[String] raise @accordprobe.ContractError {
  let headers : Json = {
    "Content-Type": "application/x-www-form-urlencoded; charset=UTF-8",
  }
  let left : Json = {
    "headers": headers,
    "body": expected,
    "matchingRules": { "body": rules },
  }
  let right : Json = { "headers": headers, "body": actual }
  @accordprobe.match_part(ResponsePart, left.stringify(), right.stringify()).map(m => {
      m.path
    },
  )
}

///|
test "forms compare decoded fields regardless of field order and escapes" {
  for
    (expected, actual, paths) in [
      ("a=1&b=2", "b=2&a=1", []),
      ("a=x+y&c=%2f", "a=x%20y&c=%2F", []),
      ("x%5B%5D=%E4%B8%AD", "x[]=中", []),
      ("a=1&b", "&a=1&&b=&", []),
      ("a=b=c", "a=b%3Dc", []),
      ("a=%zz&b=%", "b=%&a=%zz", []),
      ("", "", []),
      ("a=1&a=2", "a=2&a=1", ["/body/a/0", "/body/a/1"]),
      ("a=1", "a=1&a=2", ["/body/a"]),
      ("a=1&a=2", "a=1", ["/body/a"]),
      ("a=1&b=2", "a=1", ["/body/b"]),
      ("a=1", "a=1&b=2", ["/body/b"]),
      ("a=1", "a=1\r\n", ["/body/a/0"]),
      ("a=1", "", ["/body/a"]),
      ("", "a=1", ["/body/a"]),
      ("a=%ff", "a=%fe", ["/body/a/0"]),
    ] {
    assert_eq(
      form_result(expected, actual, {}),
      paths,
      msg=expected + " " + actual,
    )
  }
}

///|
test "form rules address fields, values and repetition" {
  let digits : Json = { "matchers": [{ "match": "regex", "regex": "\\d+" }] }
  let typed : Json = { "matchers": [{ "match": "type" }] }
  let bounded : Json = { "matchers": [{ "match": "type", "min": 2, "max": 3 }] }
  let equal : Json = { "matchers": [{ "match": "equality" }] }
  let integer : Json = { "matchers": [{ "match": "integer" }] }
  let decimal : Json = { "matchers": [{ "match": "decimal" }] }
  let either : Json = {
    "combine": "OR",
    "matchers": [
      { "match": "regex", "regex": "\\d+" },
      { "match": "include", "value": "z" },
    ],
  }
  let cases : Array[(Json, String, String, Array[String])] = [
    ({ "$.a": typed }, "a=1&b=2", "a=x&b=3", ["/body/b/0"]),
    ({ "$.a": digits }, "a=1", "a=22&a=3", []),
    ({ "$.a": digits }, "a=1", "a=2&a=x", ["/body/a/1"]),
    ({ "$.a": digits }, "a=1", "a=2x", ["/body/a/0"]),
    ({ "$['a']": typed }, "a=1&a=2", "a=9", []),
    ({ "$.a": bounded }, "a=1", "a=8", ["/body/a"]),
    ({ "$.a": bounded }, "a=1", "a=8&a=9", []),
    ({ "$.a": bounded }, "a=1", "a=8&a=9&a=7&a=6", ["/body/a"]),
    ({ "$.a": equal }, "a=1", "a=1&a=1", ["/body/a"]),
    ({ "$.a[0]": typed }, "a=1&a=2", "a=9&a=2", []),
    ({ "$.a[0]": typed }, "a=1&a=2", "a=9&a=3", ["/body/a/1"]),
    ({ "$.a[*]": typed }, "a=1", "a=9&a=8", ["/body/a"]),
    ({ "$.*": typed }, "a=1&b=2", "a=9&b=8&c=1", ["/body/c"]),
    ({ "$": typed, "$.b": equal }, "a=1&b=2", "a=9&b=3", ["/body/b/0"]),
    ({ "$.a": integer }, "a=1", "a=007", []),
    ({ "$.a": integer }, "a=1", "a=9.5", ["/body/a/0"]),
    ({ "$.a": decimal }, "a=1.5", "a=-2.25e3", []),
    ({ "$.a": decimal }, "a=1.5", "a=", ["/body/a/0"]),
    ({ "$.a": either }, "a=1", "a=zz", []),
    ({ "$.a": either }, "a=1", "a=yy", ["/body/a/0"]),
  ]
  for item in cases {
    let (rules, expected, actual, paths) = item
    assert_eq(form_result(expected, actual, rules), paths, msg=actual)
  }
  for path in ["$.missing", "$.a[1]", "$.a.b"] {
    assert_true(
      (Some(form_result("a=1", "a=1", Json(Map([(path, typed)])))) catch {
        _ => None
      })
      is None,
      msg=path,
    )
  }
}

///|
test "form exchanges send and check raw bytes" {
  let request =
    #|{"method":"POST","path":"/login","headers":{"Content-Type":"application/x-www-form-urlencoded"},"body":"user=a+b&next=%2f"}
  let response =
    #|{"status":200,"headers":{"Content-Type":"application/x-www-form-urlencoded"},"body":"token=x&ok=1","matchingRules":{"body":{"$.token":{"matchers":[{"match":"type"}]}}}}
  let plan = @accordprobe.prepare_exchange(request, response)
  assert_eq(plan.payload, Some(b"user=a+b&next=%2f"))
  assert_eq(
    plan.request_headers()["content-type"],
    "application/x-www-form-urlencoded",
  )
  let media = { "content-type": "application/x-www-form-urlencoded" }
  assert_eq(plan.check(200, media, b"ok=1&token=y%20z"), [])
  assert_eq(plan.check(200, media, b"ok=2&token=y").map(m => m.path), [
    "/body/ok/0",
  ])
  assert_eq(plan.check(200, media, b"").length(), 2)
  let structured = request.replace_all(
    old="\"user=a+b&next=%2f\"",
    new="{\"user\":\"a\"}",
  )
  assert_true(
    (Some(@accordprobe.prepare_exchange(structured, response)) catch {
      _ => None
    })
    is None,
  )
}

///|
test "request generators replace one form field and escape its value" {
  let source = (path : String) => {
    let rule : Json = { "type": "RandomInt", "min": 42, "max": 42 }
    let part : Json = {
      "method": "POST",
      "path": "/",
      "headers": { "content-type": "application/x-www-form-urlencoded" },
      "body": "z=%7e&id=1&id=2&q=x%20y",
      "generators": { "body": Json(Map([(path, rule)])) },
    }
    part.stringify()
  }
  for
    (path, body) in [
      ("$.id", "z=%7e&id=42&id=2&q=x%20y"),
      ("$.id[1]", "z=%7e&id=1&id=42&q=x%20y"),
      ("$.id[*]", "z=%7e&id=42&id=42&q=x%20y"),
    ] {
    guard @accordprobe.parse_json(stream().generate(Request, source(path)))
      is { "body": String(text), .. } else {
      fail("form body")
    }
    assert_eq(text, body)
  }
  for path in ["$.missing", "$.id[2]", "$.*", "$.id.x"] {
    assert_true(
      (Some(stream().generate(Request, source(path))) catch { _ => None })
      is None,
      msg=path,
    )
  }
}
