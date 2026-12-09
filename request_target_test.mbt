///|
fn query_contract(
  query : Json,
  path~ : String = "/search",
) -> @accordprobe.Contract raise {
  let pact : Json = {
    "consumer": { "name": "search-ui" },
    "provider": { "name": "catalog" },
    "metadata": { "pactSpecification": { "version": "3.0.0" } },
    "interactions": [
      {
        "description": "filtered search",
        "request": { "method": "GET", "path": path, "query": query },
        "response": { "status": 200, "body": { "ok": true } },
      },
    ],
  }
  @accordprobe.compile(pact.stringify())
}

///|
test "query encoding preserves repeated order and protects delimiters" {
  let c = query_contract({
    "tag": ["a&b", "x=y", "+ %/#?"],
    "page": ["2"],
    "empty": [""],
  })
  assert_eq(
    c.request_target(0),
    "/search?empty=&page=2&tag=a%26b&tag=x%3Dy&tag=%2B%20%25%2F%23%3F",
  )
  assert_eq(
    @accordprobe.compile(c.encode()).request_target(0),
    c.request_target(0),
  )
  assert_true(
    @accordprobe.Session::new(c).action()
    is Send("/search?empty=&page=2&tag=a%26b&tag=x%3Dy&tag=%2B%20%25%2F%23%3F"),
  )
  assert_eq(
    query_contract({ "q": ["中文😀"] }).request_target(0),
    "/search?q=%E4%B8%AD%E6%96%87%F0%9F%98%80",
  )
  assert_eq(query_contract({ "": [""] }).request_target(0), "/search?=")
  assert_eq(
    query_contract({ "x": ["%20"] }, path="/a%2Fb").request_target(0),
    "/a%2Fb?x=%2520",
  )
}

///|
test "query key ordering is deterministic while value order is significant" {
  let a = query_contract({ "zz": ["2"], "a": ["x", "y"] })
  let b = query_contract({ "a": ["x", "y"], "zz": ["2"] })
  assert_eq(a.request_target(0), b.request_target(0))
  assert_eq(
    query_contract({ "z": ["1"], "aa": ["2"] }).request_target(0),
    "/search?aa=2&z=1",
  )
  assert_eq(
    query_contract({ "a": ["y", "x"], "zz": ["2"] }).request_target(0),
    "/search?a=y&a=x&zz=2",
  )
  assert_eq(query_contract(Json::empty_object()).request_target(0), "/search")
  assert_eq(@accordprobe.compile(fixture()).request_target(0), "/items/7")
  assert_true((Some(a.request_target(-1)) catch { _ => None }) is None)
  assert_true((Some(a.request_target(1)) catch { _ => None }) is None)
  guard a.interaction(0) is { "request": Object(request), .. } else {
    fail("request")
  }
  request["query"] = { "injected": ["value"] }
  assert_eq(a.request_target(0), "/search?a=x&a=y&zz=2")
  assert_eq(
    @accordprobe.compile(a.encode()).request_target(0),
    a.request_target(0),
  )
}

///|
test "unsupported query shapes never drop or coerce values" {
  let invalid : Array[Json] = [
    "q=1",
    null,
    { "x": "one" },
    { "x": [] },
    { "x": [1] },
    { "x": [true] },
    { "x": [null] },
    { "x": ["ok", null] },
  ]
  for bad in invalid {
    assert_true((Some(query_contract(bad)) catch { _ => None }) is None)
  }
  assert_eq(
    query_contract({ "q": ["recovered"] }).request_target(0),
    "/search?q=recovered",
  )
}

///|
test "pair and target limits accept boundaries and reject overflow" {
  let values = Array::make(256, Json(""))
  assert_eq(
    query_contract({ "x": Json(values) }).request_target(0).split("&").count(),
    256,
  )
  values.push(Json(""))
  assert_true(
    (Some(query_contract({ "x": Json(values) })) catch { _ => None }) is None,
  )
  // /search?q= is ten ASCII characters, leaving 8182 unreserved characters.
  let limit = String::from_array(Array::make(8182, 'a'))
  assert_eq(query_contract({ "q": [limit] }).request_target(0).length(), 8192)
  assert_true(
    (Some(query_contract({ "q": [limit + "a"] })) catch { _ => None }) is None,
  )
  let expanded = String::from_array(Array::make(3000, '中'))
  assert_true(
    (Some(query_contract({ "q": [expanded] })) catch { _ => None }) is None,
  )
}

///|
fn decode_component(encoded : String) -> String raise {
  let bytes : Array[Byte] = []
  let mut i = 0
  while i < encoded.length() {
    if encoded.code_unit_at(i) == '%' {
      let digit = fn(c : UInt16) {
        if c >= '0' && c <= '9' {
          c.to_int() - 48
        } else {
          c.to_int() - 55
        }
      }
      bytes.push(
        (digit(encoded.code_unit_at(i + 1)) * 16 +
        digit(encoded.code_unit_at(i + 2))).to_byte(),
      )
      i += 3
    } else {
      bytes.push(encoded.code_unit_at(i).to_int().to_byte())
      i += 1
    }
  }
  @utf8.decode(Bytes::from_array(bytes), ignore_bom=false)
}

///|
test "percent encoding round trips ASCII controls and Unicode without form coercion" {
  for
    text in [
      String::from_array(Array::makei(128, i => i.unsafe_to_char())),
      "中文😀+ %&=",
      "\u{feff}value",
      "-._~AZaz09",
    ] {
    let target = query_contract({ "key": [text] }).request_target(0)
    assert_eq(decode_component(target[12:].to_owned()), text)
  }
}
