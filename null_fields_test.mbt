///|
test "optional fields recorded as null count as absent" {
  let plan = @accordprobe.prepare_exchange(
    "{\"method\":\"GET\",\"path\":\"/loans\",\"query\":null,\"headers\":null,\"matchingRules\":null}",
    "{\"status\":200,\"headers\":null,\"body\":{\"id\":1},\"matchingRules\":null,\"generators\":null}",
  )
  assert_eq(plan.target, "/loans")
  let reply = Map([("content-type", "application/json")])
  assert_eq(plan.check(200, reply, b"{\"id\":1}"), [])
  assert_eq(plan.check(200, reply, b"{\"id\":2}").map(d => d.path), ["/body/id"])
  // A category holds rules, so null in its place stays an error.
  let broken = Some(
    @accordprobe.prepare_exchange(
      "{\"method\":\"GET\",\"path\":\"/\"}", "{\"status\":200,\"matchingRules\":{\"body\":null}}",
    ),
  ) catch {
    _ => None
  }
  assert_true(broken is None)
}

///|
test "generator categories without generators are skipped" {
  let stream = @accordprobe.Generation::new(Provider, Bytes::make(32, b'\x01'))
  let part = fn(generators : String) {
    "{\"method\":\"GET\",\"path\":\"/a\",\"headers\":{\"X-Id\":\"1\"},\"generators\":" +
    generators +
    "}"
  }
  let plain = "{\"method\":\"GET\",\"path\":\"/a\",\"headers\":{\"X-Id\":\"1\"}}"
  for
    generators in [
      "null", "{}", "{\"path\":{}}", "{\"path\":null}", "{\"method\":{},\"status\":{},\"query\":{},\"body\":{},\"header\":null}",
    ] {
    assert_eq(stream.generate(Request, part(generators)), plain)
  }
  // An empty category leaves the others in force.
  assert_eq(
    stream.generate(
      Request,
      part(
        "{\"path\":{},\"header\":{\"X-Id\":{\"type\":\"RandomInt\",\"min\":7,\"max\":7}}}",
      ),
    ),
    plain.replace(old="\"1\"", new="\"7\""),
  )
  for
    (generators, reason) in [
      ("{\"cookie\":{}}", "/generators/cookie: unsupported field"),
      (
        "{\"method\":{\"type\":\"RandomInt\"}}", "/generators/method: unsupported field",
      ),
      ("{\"path\":{\"min\":1}}", "/generators/path/type: missing"),
    ] {
    try ignore(stream.generate(Request, part(generators))) catch {
      @accordprobe.Invalid(text) => assert_true(text.contains(reason), msg=text)
    } noraise {
      _ => fail("accepted " + generators)
    }
  }
}
