///|
/// A contract as other tools write it: Broker fields and empty categories.
let stored_contract =
  #|{"_id":"0","createdAt":"2026-12-30T00:00:00+00:00","_links":{"self":{"href":"http://broker/pacts/1"}},"consumer":{"name":"ui"},"provider":{"name":"api"},"metadata":{"pactSpecification":{"version":"3.0.0"}},"interactions":[{"_id":"7f","description":"read","request":{"method":"GET","path":"/notes/été 1"},"response":{"status":200,"headers":{"Content-Type":"application/json"},"body":{"day":"2024-02-29"},"matchingRules":{"status":{},"header":{},"path":{"combine":"AND","matchers":[]},"body":{"$.day":{"combine":"AND","matchers":[{"match":"date","date":"yyyy-MM-dd"}]}}}}}]}

///|
test "Broker fields, empty categories and V3 format keys load unchanged" {
  let plan = @accordprobe.compile(stored_contract)
  assert_eq(plan.request_target(0), "/notes/%C3%A9t%C3%A9%201")
  assert_eq(
    plan.match_response(0, 200, "application/json", "{\"day\":\"2025-01-31\"}"),
    [],
  )
  assert_eq(
    plan
    .match_response(0, 200, "application/json", "{\"day\":\"2025-02-31\"}")
    .map(d => d.path),
    ["/body/day"],
  )
  assert_true(plan.encode().contains("createdAt"))
  for
    (old, new) in [
      ("\"createdAt\"", "\"created\""),
      ("\"_id\":\"7f\"", "\"id\":\"7f\""),
      ("\"status\":{},", "\"status\":{\"matchers\":[{\"match\":\"type\"}]},"),
      ("\"header\":{},", "\"headers\":{},"),
      ("\"date\":\"yyyy-MM-dd\"", "\"time\":\"yyyy-MM-dd\""),
    ] {
    let changed = stored_contract.replace_all(old~, new~)
    assert_true(changed != stored_contract)
    assert_true(
      (Some(@accordprobe.compile(changed)) catch { _ => None }) is None,
    )
  }
}

///|
test "each calendar matcher reads its V3 format key" {
  for
    (kind, format, good, bad) in [
      ("date", "dd/MM/yyyy", "31/12/2026", "2026-12-31"),
      ("time", "HH:mm", "23:59", "24:00"),
      ("timestamp", "yyyy-MM-dd HH:mm", "2026-12-31 23:59", "2026-12-31"),
      ("datetime", "yyyy-MM-dd HH:mm", "2026-12-31 23:59", "2026-12-31"),
    ] {
    for key in [kind, "format"] {
      let rule = Map([("match", Json(kind)), (key, Json(format))])
      let expected : Json = {
        "body": { "at": good },
        "matchingRules": { "body": { "$.at": { "matchers": [Json(rule)] } } },
      }
      for (value, count) in [(good, 0), (bad, 1)] {
        assert_eq(
          @accordprobe.match_part(
            ResponsePart,
            expected.stringify(),
            Json({ "body": { "at": value } }).stringify(),
          ).length(),
          count,
        )
      }
    }
  }
}

///|
test "request paths are encoded once and textual media compare as text" {
  for
    (path, target) in [
      ("/a b", "/a%20b"),
      ("/中文/😀", "/%E4%B8%AD%E6%96%87/%F0%9F%98%80"),
      ("/a%20b%2Fc", "/a%20b%2Fc"),
      ("/a\"<>^`{}", "/a%22%3C%3E%5E%60%7B%7D"),
      ("/~a;b=c,d@e:f!$&'()*+[x]|y", "/~a;b=c,d@e:f!$&'()*+[x]|y"),
    ] {
    let request = Json({ "method": "GET", "path": path }).stringify()
    let plan = @accordprobe.prepare_exchange(request, "{\"status\":200}")
    assert_eq(plan.target, target)
  }
  for path in ["/a\\b", "/a\nb", "//host", "/a?b", "/a#b"] {
    let request = Json({ "method": "GET", "path": path }).stringify()
    assert_true(
      (Some(@accordprobe.prepare_exchange(request, "{\"status\":200}")) catch {
        _ => None
      })
      is None,
    )
  }
  for
    media in [
      "application/yaml", "application/openapi+yaml", "application/javascript", "application/x-ndjson",
    ] {
    let plan = @accordprobe.prepare_exchange(
      "{\"method\":\"POST\",\"path\":\"/\",\"headers\":{\"Content-Type\":\"\{media}\"},\"body\":\"a: é\\n\"}",
      "{\"status\":200,\"headers\":{\"Content-Type\":\"\{media}\"},\"body\":\"id: 1\",\"matchingRules\":{\"body\":{\"$\":{\"matchers\":[{\"match\":\"regex\",\"regex\":\"id: [0-9]+\"}]}}}}",
    )
    assert_eq(plan.payload, Some(b"a: \xc3\xa9\n"))
    let headers = Map([("content-type", media)])
    assert_eq(plan.check(200, headers, b"id: 42"), [])
    assert_eq(plan.check(200, headers, b"id: x").map(d => d.path), ["/body"])
  }
}
