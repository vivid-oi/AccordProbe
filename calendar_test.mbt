///|
test "strict calendar parsing with offsets and leap centuries" {
  for
    (kind, fmt, yes, no) in [
      ("date", "dd/MM/yyyy", "29/02/2000", "29/02/1900"),
      ("date", "yyyy-MM-dd", "2024-04-30", "2024-04-31"),
      ("time", "HH:mm:ss.SSS", "23:59:59.999", "24:00:00.000"),
      ("time", "HH:mm", "12:05", "12:60"),
      (
        "datetime", "yyyy-MM-dd'T'HH:mm:ssXXX", "2024-02-29T12:00:00Z", "2024-02-29T12:00:00+18:01",
      ),
      (
        "timestamp", "yyyyMMdd HHmmssZ", "20231231 235959-0400", "20230101 120060+0000",
      ),
    ] {
    let c = response_contract({
      "body": yes,
      "matchingRules": {
        "body": { "$": { "matchers": [{ "match": kind, "format": fmt }] } },
      },
    })
    for bad in [no, yes + " ", "", "1"] {
      assert_eq(
        c.match_response(0, 200, "", Json(bad).stringify())[0].path,
        "/body",
      )
    }
    assert_eq(c.match_response(0, 200, "", Json(yes).stringify()), [])
  }
}

///|
test "malformed calendar format is a contract error" {
  for fmt in ["yyyy-MM", "yyyy-QQ-dd", "yyyy-MM-dd'", "yyyy-MM-dd-dd"] {
    let result = Some(
      response_contract({
        "body": "x",
        "matchingRules": {
          "body": { "$": { "matchers": [{ "match": "date", "format": fmt }] } },
        },
      }),
    ) catch {
      _ => None
    }
    assert_true(result is None)
  }
}
