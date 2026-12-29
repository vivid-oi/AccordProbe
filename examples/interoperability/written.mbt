///|
priv struct Written {
  name : String
  ok : Bool
  path : String
  target : String
  response : String
  media : String
  header : (String, String)?
  body : String
}

///|
fn written(
  name : String,
  ok : Bool,
  response : String,
  body : String,
  path~ : String = "",
  target~ : String = "",
  media~ : String = "application/json",
  header? : (String, String),
) -> Written {
  { name, ok, path, target, response, media, header, body, }
}

///|
/// Pairs of accepted and rejected replies for shapes that other tools write.
fn written_examples() -> Array[Written] {
  let open =
    #|{"status":200,"body":{"a":{}},"matchingRules":{"status":{},"header":{},"body":{}}}
  let none =
    #|{"status":200,"headers":{"Content-Type":"application/json"},"body":null}
  let equal =
    #|{"status":200,"body":{"a":{"b":1}},"matchingRules":{"body":{"$":{"matchers":[{"match":"type"}]},"$.a":{"matchers":[{"match":"equality"}]}}}}
  let tags =
    #|{"status":200,"headers":{"X-Tags":"a, b"}}
  let cache =
    #|{"status":200,"headers":{"Cache-Control":"no-store, private"},"matchingRules":{"header":{"Cache-Control":{"matchers":[{"match":"regex","regex":"[a-z-]+"}]}}}}
  let day =
    #|{"status":200,"body":{"day":"2024-02-29"},"matchingRules":{"body":{"$.day":{"matchers":[{"match":"date","date":"yyyy-MM-dd"}]}}}}
  let yaml =
    #|{"status":200,"headers":{"Content-Type":"application/yaml"},"body":"id: 1\n"}
  let note =
    #|{"status":200,"body":{"id":1}}
  let path = "/written/été 1"
  let target = "/written/%C3%A9t%C3%A9%201"
  let other = "/written/été 2"
  let other_target = "/written/%C3%A9t%C3%A9%202"
  [
    written("empty object accepts fields", true, open, "{\"a\":{\"b\":1}}"),
    written("empty object rejects an array", false, open, "{\"a\":[]}"),
    written("null body without bytes", true, none, ""),
    written("null body with bytes", false, none, "null"),
    written("equality under a type rule", true, equal, "{\"a\":{\"b\":1}}"),
    written(
      "equality rejects an extra field", false, equal, "{\"a\":{\"b\":1,\"c\":2}}",
    ),
    written("header list spacing", true, tags, "", header=("X-Tags", "a,b")),
    written("header list order", false, tags, "", header=("X-Tags", "b, a")),
    written(
      "list header rule for each item",
      true,
      cache,
      "",
      header=("Cache-Control", "no-store, no-cache"),
    ),
    written(
      "list header rule rejects one item",
      false,
      cache,
      "",
      header=("Cache-Control", "no-store, max-age=5"),
    ),
    written("date key", true, day, "{\"day\":\"2026-12-30\"}"),
    written(
      "date key rejects a bad day", false, day, "{\"day\":\"2026-02-30\"}",
    ),
    written("YAML text", true, yaml, "id: 1\n", media="application/yaml"),
    written(
      "YAML text differs",
      false,
      yaml,
      "id: 2\n",
      media="application/yaml",
    ),
    written("encoded path", true, note, "{\"id\":1}", path~, target~),
    written(
      "encoded path with a changed body",
      false,
      note,
      "{\"id\":2}",
      path=other,
      target=other_target,
    ),
  ]
}

///|
/// Both verifiers read one file with the fields that a Pact Broker adds.
async fn written_batch(
  moon : String,
  node : String,
  path : String,
  report : String,
  port : String,
  replies : Map[String, Reply],
) -> Unit {
  let cases = written_examples()
  let items : Array[Json] = []
  for i, item in cases {
    let url = if item.path.is_empty() { "/written/\{i}" } else { item.path }
    let target = if item.target.is_empty() { url } else { item.target }
    replies[target] = {
      request: "",
      media: item.media,
      header: item.header,
      body: item.body,
    }
    items.push({
      "_id": "stored-\{i}",
      "description": item.name,
      "request": { "method": "GET", "path": url },
      "response": @json.parse(item.response),
    })
  }
  let pact : Json = {
    "consumer": { "name": "written" },
    "provider": { "name": "elsewhere" },
    "interactions": Json(items),
    "metadata": { "pactSpecification": { "version": "3.0.0" } },
    "createdAt": "2026-12-30T00:00:00+00:00",
    "_links": { "self": { "href": "http://broker.invalid/pacts/1" } },
  }
  @fs.write_file(path[:], pact.stringify())
  let ours = @shell.Cmd(moon, [
    "run",
    "--target",
    "wasm",
    "cmd/probe",
    "--",
    "--http",
    path,
    "http://127.0.0.1:" + port,
  ]).output()
  guard ours.exit_code() == 1 &&
    @json.parse(ours.stdout()) is { "interactions": Array(rows), .. } &&
    rows.length() == cases.length() else {
    fail("written contract: " + ours.stderr() + ours.stdout())
  }
  for i, row in rows {
    guard row is { "errors": [], "mismatches": Array(diffs), .. } &&
      diffs.is_empty() == cases[i].ok else {
      fail(cases[i].name + ": unexpected verdict " + row.stringify())
    }
  }
  if @fs.exists(report[:]) {
    @fs.remove(report[:])
  }
  let other = @shell.Cmd(
    node,
    [
      reference_cli, "verifier", "--file", path, "--hostname", "127.0.0.1", "--port",
      port, "--no-colour", "--json", report,
    ],
    env={ "PACT_DO_NOT_TRACK": "true" },
  ).output()
  guard other.exit_code() == 1 &&
    @json.parse(@fs.read_file(report[:]).text())
    is { "interactionResults": Array(results), .. } &&
    results.length() == cases.length() else {
    fail("written contract, reference: " + other.stderr())
  }
  let outcomes = Map([])
  for row in results {
    guard row is { "description": String(name), "result": String(outcome), .. } else {
      fail("invalid reference row")
    }
    outcomes[name] = outcome == "OK"
  }
  for item in cases {
    if outcomes.get(item.name) != Some(item.ok) {
      fail(item.name + ": Pact Verifier disagrees")
    }
  }
  println("\{cases.length()} contracts written by other tools agreed")
}
