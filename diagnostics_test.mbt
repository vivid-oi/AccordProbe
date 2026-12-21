///|
test "explanations distinguish inherited and direct rules and truncate only details" {
  let c = response_contract({
    "body": { "users": [{ "id": 1, "token": "secret" }] },
    "matchingRules": {
      "body": {
        "$.users": { "matchers": [{ "match": "type" }] },
        "$.users[*].token": {
          "matchers": [{ "match": "regex", "regex": "secret" }],
        },
      },
    },
  })
  let s = @accordprobe.Session::new(c)
  assert_true((Some(s.explain()) catch { _ => None }) is None)
  s.accept(
    Response(200, "", "{\"users\":[{\"id\":\"hidden\",\"token\":\"private\"}]}"),
  )
  let full = s.explain()
  assert_true(
    full
    is {
      "total": 2,
      "details": [
        { "rule": { "source": "inherited", "weight": 4, .. }, .. },
        { "rule": { "source": "direct", "weight": 8, .. }, .. },
      ],
      ..
    },
  )
  for word in ["secret", "private", "hidden"] {
    assert_false(full.stringify().contains(word))
  }
  assert_true(
    s.explain(limit=1) is { "total": 2, "omitted": 1, "details": [_], .. },
  )
  assert_eq(s.explain(), full)
  assert_eq(s.exit_code(), 1)
}

///|
test "transport diagnostics omit arbitrary failure strings" {
  let s = @accordprobe.Session::new(@accordprobe.compile(fixture()))
  s.accept(Failed("secret token"))
  assert_false(s.explain().stringify().contains("secret"))
  assert_true(s.explain() is { "execution_errors": 1, "exit_code": 2, .. })
}
