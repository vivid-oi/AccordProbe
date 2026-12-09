///|
fn stateful() -> @accordprobe.Contract raise {
  @accordprobe.compile(
    fixture().replace_all(
      old="\"description\":\"lookup\"",
      new="\"description\":\"lookup\",\"providerStates\":[{\"name\":\"database\",\"params\":{\"id\":7}},{\"name\":\"cache\"}]",
    ),
  )
}

///|
test "lifecycle sets up in order and cleans in reverse after mismatch" {
  let s = @accordprobe.Session::new(stateful())
  assert_eq(s.exit_code(), 2)
  assert_true((Some(s.report()) catch { _ => None }) is None)
  assert_true(s.action() is Setup("database", _))
  s.accept(Ack)
  assert_true(s.action() is Setup("cache", _))
  s.accept(Ack)
  assert_true(s.action() is Send("/items/7"))
  s.accept(Response(404, "", "{}"))
  assert_true(s.action() is Cleanup("cache", _))
  s.accept(Ack)
  assert_eq(s.exit_code(), 2)
  assert_true(s.action() is Cleanup("database", _))
  s.accept(Ack)
  assert_true(s.action() is Done)
  assert_eq(s.exit_code(), 1)
  assert_eq(s.report().stringify(), s.report().stringify())
}

///|
test "failed setup cleans partial state and never sends request" {
  let s = @accordprobe.Session::new(stateful())
  s.accept(Ack)
  s.accept(Failed("partially created cache"))
  assert_true(s.action() is Cleanup("cache", _))
  s.accept(Ack)
  s.accept(Ack)
  assert_true(s.action() is Done)
  assert_eq(s.exit_code(), 2)
  assert_true(s.report() is [{ "errors": [String(_)], .. }])
}

///|
test "bad event does not advance or corrupt pending action" {
  let s = @accordprobe.Session::new(stateful())
  assert_true(
    (Some(s.accept(Response(200, "", "{}"))) catch { _ => None }) is None,
  )
  assert_true(s.action() is Setup("database", _))
  guard s.action() is Setup(_, Object(p)) else { fail("setup") }
  p["id"] = Json(9)
  assert_true(s.action() is Setup(_, { "id": Number(7.0, ..), .. }))
  s.accept(Ack)
  s.accept(Ack)
  assert_true((Some(s.accept(Ack)) catch { _ => None }) is None)
  assert_true(s.action() is Send(_))
  s.accept(Failed("connection reset"))
  s.accept(Ack)
  s.accept(Ack)
  assert_eq(s.exit_code(), 2)
  assert_true((Some(s.accept(Ack)) catch { _ => None }) is None)
}

///|
test "cleanup failure aborts later interactions but attempts remaining cleanup" {
  let first = stateful().interaction(0)
  let second = stateful().interaction(0)
  guard second is Object(o) else { fail("object") }
  o["description"] = Json("later")
  let base = @accordprobe.parse_json(stateful().encode())
  guard base is Object(root) else { fail("root") }
  root["interactions"] = Json([first, second])
  let s = @accordprobe.Session::new(@accordprobe.compile(base.stringify()))
  s.accept(Ack)
  s.accept(Ack)
  s.accept(Response(200, "", "{\"id\":8,\"name\":\"item\",\"tags\":[\"one\"]}"))
  s.accept(Failed("cannot delete cache"))
  assert_true(s.action() is Cleanup("database", _))
  s.accept(Ack)
  assert_true(s.action() is Done)
  assert_true(
    s.report()
    is [_, { "errors": [String("skipped because prior cleanup failed")], .. }],
  )
  assert_eq(s.exit_code(), 2)
}

///|
test "malformed actual response still cleans all states" {
  let s = @accordprobe.Session::new(stateful())
  s.accept(Ack)
  s.accept(Ack)
  s.accept(Response(200, "", "{broken"))
  assert_true(s.action() is Cleanup("cache", _))
  s.accept(Ack)
  s.accept(Ack)
  assert_eq(s.exit_code(), 2)
}

///|
test "stateless success and report mutation isolation" {
  let s = @accordprobe.Session::new(@accordprobe.compile(fixture()))
  s.accept(Response(200, "", "{\"id\":8,\"name\":\"item\",\"tags\":[\"one\"]}"))
  assert_eq(s.exit_code(), 0)
  let before = s.report().stringify()
  guard s.report() is [Object(o)] else { fail("report") }
  o["errors"] = Json(["injected"])
  assert_eq(s.report().stringify(), before)
  assert_eq(s.exit_code(), 0)
}

///|
test "after successful cleanup a later interaction runs with a fresh report" {
  let c = stateful()
  guard @accordprobe.parse_json(c.encode()) is Object(root) else {
    fail("root")
  }
  let second = c.interaction(0)
  guard second is Object(o) else { fail("item") }
  o["description"] = Json("retry")
  root["interactions"] = Json([c.interaction(0), second])
  let s = @accordprobe.Session::new(
    @accordprobe.compile(Json(root).stringify()),
  )
  s.accept(Failed("setup unavailable"))
  s.accept(Ack)
  assert_true(s.action() is Setup("database", _))
  s.accept(Ack)
  s.accept(Ack)
  s.accept(Response(200, "", "{\"id\":8,\"name\":\"item\",\"tags\":[\"one\"]}"))
  s.accept(Ack)
  s.accept(Ack)
  assert_true(
    s.report()
    is [{ "errors": [String(_)], .. }, { "errors": [], "mismatches": [], .. }],
  )
  assert_eq(s.exit_code(), 2)
}
