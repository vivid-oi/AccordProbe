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
