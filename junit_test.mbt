///|
test "JUnit reports pass, assertion failure and execution error in pact order" {
  let source = @accordprobe.parse_json(fixture())
  guard source is Object(root) && root["interactions"] is Array(items) else {
    fail("fixture")
  }
  items.push({
    "description": "mismatch <&\"'>\n🍵",
    "request": { "method": "GET", "path": "/check" },
    "response": { "status": 200, "body": { "x&": true } },
  })
  items.push({
    "description": "transport failure",
    "request": { "method": "GET", "path": "/check" },
    "response": { "status": 200 },
  })
  let session = @accordprobe.Session::new(
    @accordprobe.compile(source.stringify()),
  )
  assert_true((Some(session.junit()) catch { _ => None }) is None)
  session.accept(
    Response(200, "", "{\"id\":7,\"name\":\"item\",\"tags\":[\"one\"]}"),
  )
  session.accept(Response(200, "", "{\"x&\":false}"))
  session.accept(Failed("lost <connection> \u0000"))
  let report = session.junit()
  let expected =
    #|<?xml version="1.0" encoding="UTF-8"?>
    #|<testsuites>
    #|  <testsuite name="ui -&gt; api" tests="3" failures="1" errors="1">
    #|    <testcase classname="ui -&gt; api" name="lookup"/>
    #|    <testcase classname="ui -&gt; api" name="mismatch &lt;&amp;&quot;&apos;&gt;&#10;🍵">
    #|      <failure message="contract mismatch">/body/x&amp;: value differs&#10;</failure>
    #|    </testcase>
    #|    <testcase classname="ui -&gt; api" name="transport failure">
    #|      <error message="execution error">transport: lost &lt;connection&gt; [XML character 0]&#10;</error>
    #|    </testcase>
    #|  </testsuite>
    #|</testsuites>
    #|
  assert_eq(report, expected)
  assert_eq(session.junit(), report)
  assert_eq(session.exit_code(), 2)
}

///|
test "JUnit identities survive marker collisions, selection and reordering" {
  let names = [
    "order\u0001", "order[XML character 1]", "order[XML character 91]XML character 1]",
  ]
  let encoded = [
    "order[XML character 1]", "order[XML character 91]XML character 1]", "order[XML character 91]XML character 91]XML character 1]",
  ]
  for order in [[0, 1, 2], [2, 1, 0]] {
    let items : Array[Json] = []
    for i in order {
      items.push({
        "description": Json(names[i]),
        "request": { "method": "GET", "path": "/" },
        "response": { "status": Json(if i == 1 { 201 } else { 200 }) },
      })
    }
    guard @accordprobe.parse_json(fixture()) is Object(root) else {
      fail("fixture")
    }
    root["interactions"] = Json(items)
    let contract = @accordprobe.compile(Json(root).stringify())
    let session = @accordprobe.Session::new(contract)
    for _ in order {
      session.accept(Response(200, "", ""))
    }
    let xml = session.junit()
    assert_eq(session.junit(), xml)
    assert_eq(session.exit_code(), 1)
    guard session.report() is Array(reports) else { fail("reports") }
    for index, i in order {
      guard reports[index] is { "description": String(name), .. } else {
        fail("identity")
      }
      assert_eq(name, names[i])
      let single = @accordprobe.Session::new(contract.select([names[i]]))
      single.accept(Response(200, "", ""))
      let fragment = "name=\"" +
        encoded[i] +
        "\"" +
        (if i == 1 { ">\n      <failure" } else { "/>" })
      assert_eq(xml.split(fragment).count(), 2)
      assert_true(single.junit().contains(fragment))
    }
  }
}
