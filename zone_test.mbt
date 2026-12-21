///|
test "named clocks distinguish elapsed hours and calendar days across DST" {
  let t = "2024-03-09T12:00:00-05:00[America/New_York]"
  assert_eq(shift(t, "+1 day"), "2024-03-10T12:00:00.000-04:00")
  assert_eq(shift(t, "+24 hours"), "2024-03-10T13:00:00.000-04:00")
  assert_eq(
    shift("2024-11-03T01:30:00-04:00[America/New_York]", "+1 hour"),
    "2024-11-03T01:30:00.000-05:00",
  )
  assert_eq(
    shift("2024-03-31T01:59:59+01:00[Europe/Berlin]", "+1 second"),
    "2024-03-31T03:00:00.000+02:00",
  )
}

///|
test "nonexistent clocks and inconsistent region offsets fail explicitly" {
  for
    t in [
      "2024-03-10T02:30:00-05:00[America/New_York]", "2024-03-09T12:00:00Z[America/New_York]",
      "2024-03-09T12:00:00Z[Missing/Place]",
    ] {
    assert_true((Some(shift(t, "now")) catch { _ => None }) is None)
  }
}
