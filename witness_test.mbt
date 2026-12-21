///|
test "generated Unicode, capture and assertion witnesses pass the contract matcher" {
  for
    pattern in [
      "^([A-Z]{3})-\\1$", "^\\p{L}{3}[茶語]$", "^(?=ORD)ORD-\\d{2,4}?$", "(?i)^ref:[a-z]+$",
      "^\\bfoo\\b$", "^\\p{Greek}+$",
    ] {
    let example : Json = {
      "body": "",
      "generators": { "body": { "$": { "type": "Regex", "regex": pattern } } },
    }
    let src = example.stringify()
    let result = stream().generate(ResponsePart, src)
    assert_eq(stream().generate(ResponsePart, src), result)
    let spec : Json = {
      "body": "",
      "matchingRules": {
        "body": {
          "$": { "matchers": [{ "match": "regex", "regex": pattern }] },
        },
      },
    }
    guard @accordprobe.parse_json(result) is { "body": String(value), .. } else {
      fail(result)
    }
    let actual : Json = { "body": value }
    assert_eq(
      @accordprobe.match_part(
        ResponsePart,
        spec.stringify(),
        actual.stringify(),
      ),
      [],
    )
  }
  let impossible =
    #|{"body":"","generators":{"body":{"$":{"type":"Regex","regex":"^(?!a)a$"}}}}
  assert_true(
    (Some(stream().generate(ResponsePart, impossible)) catch { _ => None })
    is None,
  )
}
