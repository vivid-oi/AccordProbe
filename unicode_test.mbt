///|
test "Unicode rules match scalar classes, boundaries and property complements" {
  for
    (pattern, yes, no) in [
      ("^\\d+$", "٣９", "三"),
      ("^\\w+$", "茶_Δ", "茶!"),
      ("^\\p{L}+$", "語Ж", "語1"),
      ("^[\\p{L}\\d]+$", "茶３", "!"),
      ("^\\P{L}+$", "42", "茶"),
      (".*\\b茶\\b.*", "喝 茶!", "茶杯"),
      ("^\\s+$", "\u3000", "a"),
      ("^.$", "😀", "😀😀"),
    ] {
    let plan = response_contract({
      "body": "x",
      "matchingRules": {
        "body": {
          "$": { "matchers": [{ "match": "regex", "regex": pattern }] },
        },
      },
    })
    assert_eq(
      plan.match_response(0, 200, "", Json(yes).stringify()),
      [],
      msg=pattern,
    )
    assert_false(
      plan.match_response(0, 200, "", Json(no).stringify()).is_empty(),
      msg=pattern,
    )
  }
}
