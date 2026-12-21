///|
test "calendar formatting and matching share weekdays, meridiem and fractions" {
  let fmt = "EEEE, d MMMM yyyy h:mm a:ss.SSSSSS"
  let part : Json = {
    "body": "",
    "generators": { "body": { "$": { "type": "DateTime", "format": fmt } } },
  }
  let generated = stream().generate(ResponsePart, part.stringify())
  guard @accordprobe.parse_json(generated) is { "body": String(text), .. } else {
    fail(generated)
  }
  assert_eq(text, "Thursday, 29 February 2024 10:20 AM:30.123000")
  let c = response_contract({
    "body": text,
    "matchingRules": {
      "body": { "$": { "matchers": [{ "match": "datetime", "format": fmt }] } },
    },
  })
  for
    (old, next, ok) in [
      ("Thursday", "Friday", false),
      ("10:", "13:", false),
      ("AM", "PM", true),
      ("29", "30", false),
      ("10:", "1:", true),
    ] {
    assert_eq(
      c
      .match_response(
        0,
        200,
        "",
        Json(text.replace_all(old~, new=next)).stringify(),
      )
      .is_empty(),
      ok,
    )
  }
}

///|
test "relative weekdays advance a full week on the same day" {
  let t = "2024-02-29T00:00:00Z"
  for
    (expr, day) in [
      ("next Thursday", "2024-03-07"),
      ("last mon", "2024-02-26"),
      ("next month", "2024-03-29"),
      ("last Feb", "2023-02-28"),
      ("next fortnight -1 day", "2024-03-13"),
    ] {
    assert_true(shift(t, expr).has_prefix(day), msg=expr)
  }
}
