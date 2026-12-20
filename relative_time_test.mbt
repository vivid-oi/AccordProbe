///|
fn shift(now : String, expr : String) -> String raise {
  let gen = @accordprobe.Generation::new(
    Provider,
    b"12345678901234567890123456789012",
    now~,
  )
  let j : Json = {
    "body": "",
    "generators": {
      "body": {
        "$": {
          "type": "DateTime",
          "expression": expr,
          "format": "yyyy-MM-dd'T'HH:mm:ss.SSSXXX",
        },
      },
    },
  }
  guard @accordprobe.parse_json(gen.generate(ResponsePart, j.stringify()))
    is { "body": String(s), .. } else {
    fail("body")
  }
  s
}

///|
test "calendar arithmetic clamps months and carries negative fractions" {
  let t = "2024-01-31T00:00:00+05:30"
  assert_eq(shift(t, "today + 1 month"), "2024-02-29T00:00:00.000+05:30")
  assert_eq(shift(t, "+1 month +1 year"), "2025-02-28T00:00:00.000+05:30")
  assert_eq(shift(t, "now - 1 millisecond"), "2024-01-30T23:59:59.999+05:30")
  assert_eq(
    shift(t, "tomorrow - 1 week + 25 hours"),
    "2024-01-26T01:00:00.000+05:30",
  )
  assert_eq(
    shift("2023-12-31T23:59:59Z", "+1 second"),
    "2024-01-01T00:00:00.000Z",
  )
}

///|
test "unsafe clocks and partial expressions fail" {
  for
    expr in [
      "+", "1 day", "+1 era", "now +1 day trailing", "+100000 days", "-1 second",
    ] {
    assert_true(
      (Some(shift("0001-01-01T00:00:00Z", expr)) catch { _ => None }) is None,
    )
  }
  assert_true(
    (Some(shift("2024-02-29T12:00:00+19:00", "")) catch { _ => None }) is None,
  )
}
