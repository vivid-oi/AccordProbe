///|
test "values compares shared entries first and uses a stable example for new names" {
  for body in ["{\"z\":2,\"a\":1}", "{\"a\":1,\"z\":2}"] {
    let example = "{\"body\":" +
      body +
      ",\"matchingRules\":{\"body\":{\"$\":{\"matchers\":[{\"match\":\"values\"}]}}}}"
    for actual in ["{}", "{\"z\":2}", "{\"x\":1,\"y\":1}"] {
      assert_eq(
        @accordprobe.match_part(
          ResponsePart,
          example,
          "{\"body\":" + actual + "}",
        ),
        [],
      )
    }
    assert_eq(
      @accordprobe.match_part(
        ResponsePart,
        example,
        "{\"body\":{\"a/b~\":2,\"z\":1}}",
      ).map(d => d.path),
      ["/body/a~1b~0", "/body/z"],
    )
  }
}
