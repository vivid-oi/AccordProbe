///|
test "bare V3 message paths generate the same UUID as rooted paths" {
  let part =
    #|{"contents":{"a":"1234-1234","keep":7},"generators":{"body":{"a":{"type":"Uuid"}}}}
  let generated = stream().generate(Message, part)
  assert_eq(
    generated,
    stream().generate(
      Message,
      part.replace_all(old="body\":{\"a", new="body\":{\"$.a"),
    ),
  )
  guard @accordprobe.parse_json(generated)
    is { "contents": { "a": String(id), "keep": 7, .. }, .. } else {
    fail(generated)
  }
  assert_eq(id.length(), 32)
}

///|
test "generator aliases cannot overwrite the same nested field" {
  let g = stream()
  let bad =
    #|{"body":{"rows":[{"id":1}]},"generators":{"body":{"rows[0].id":{"type":"RandomInt","min":2,"max":2},"$['rows'][0].id":{"type":"RandomInt","min":3,"max":3}}}}
  try ignore(g.generate(Request, bad)) catch {
    @accordprobe.Invalid(s) =>
      assert_true(s.contains("duplicate generator target"))
  } noraise {
    _ => fail("alias accepted")
  }
  let good =
    #|{"body":{"rows":[{"id":1}]},"generators":{"body":{"rows[0].id":{"type":"RandomInt","min":2,"max":2}}}}
  assert_eq(g.generate(Request, good), "{\"body\":{\"rows\":[{\"id\":2}]}}")
}
