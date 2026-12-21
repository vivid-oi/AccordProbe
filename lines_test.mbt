///|
test "custom transports preserve physical lines without guessing delimiters" {
  let request =
    #|{"method":"POST","path":"/","headers":{"X-ID":["one,two","three"]},"body":42}
  let response =
    #|{"status":200,"headers":{"Set-Cookie":["a=1; Expires=Wed, 21 Oct 2037 07:28:00 GMT","b=2"]}}
  assert_true(
    (Some(@accordprobe.prepare_exchange(request, response)) catch { _ => None })
    is None,
  )
  let p = @accordprobe.prepare_lines(request, response)
  assert_eq(p.lines, [
    ("x-id", "one,two"),
    ("x-id", "three"),
    ("content-type", "application/json"),
  ])
  let a = ("Set-Cookie", "a=1; Expires=Wed, 21 Oct 2037 07:28:00 GMT")
  let b = ("set-cookie", "b=2")
  assert_false(p.check(200, [b, a], b"").is_empty())
  assert_false(p.check(200, [(a.0, a.1 + ", " + b.1)], b"").is_empty())
  for
    bad in [
      [("x", "a\r\nb")],
      [("Content-Type", "text/plain"), ("content-type", "text/plain")],
    ] {
    assert_true((Some(p.check(200, bad, b"")) catch { _ => None }) is None)
  }
  assert_eq(p.check(200, [a, b], b""), [])
}
