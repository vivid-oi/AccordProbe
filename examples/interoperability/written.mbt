///|
priv struct Written {
  name : String
  ok : Bool
  path : String
  target : String
  generators : Json
  states : Json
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
  generators~ : Json = {},
  states~ : Json = [],
  media~ : String = "application/json",
  header? : (String, String),
) -> Written {
  { name, ok, path, target, generators, states, response, media, header, body, }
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
  let count =
    #|{"status":200,"headers":{"X-Total":"12"},"matchingRules":{"header":{"X-Total":{"matchers":[{"match":"integer"}]}}}}
  let shelf =
    #|{"status":200,"headers":{"Content-Type":"application/xml"},"body":"<shelf id='1'><price>9.50</price></shelf>","matchingRules":{"body":{"$.shelf['@id']":{"matchers":[{"match":"integer"}]},"$.shelf.price.#text":{"matchers":[{"match":"decimal"}]}}}}
  let books =
    #|{"status":200,"headers":{"Content-Type":"application/xml"},"body":"<shelf><book><title>A</title></book><book><title>A</title></book></shelf>","matchingRules":{"body":{"$.shelf.book":{"matchers":[{"match":"type"}]}}}}
  let plain =
    #|{"status":200,"body":"OK"}
  let markup =
    #|{"status":200,"body":"<shelf><id>1</id></shelf>"}
  let any_text =
    #|{"status":200,"headers":{"Content-Type":"text/plain"},"body":"OK","matchingRules":{"body":{"$":{"matchers":[{"match":"type"}]}}}}
  let unused =
    #|{"status":200,"headers":null,"body":{"id":1},"matchingRules":null,"generators":null}
  let first =
    #|{"status":200,"headers":{"Content-Type":"application/xml"},"body":"<shelf><book>A</book></shelf>","matchingRules":{"body":{"$.shelf.book[*]":{"matchers":[{"match":"type"}]}}}}
  let nothing : Json = { "path": {}, "method": {}, "header": null }
  let bare : Json = [{ "name": "a loan", "params": null }]
  let loan : Json = {
    "path": {
      "type": "ProviderState",
      "expression": "/written/loans/\u0024{id}",
    },
  }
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
    written(
      "integer rule on a header",
      true,
      count,
      "",
      header=("X-Total", "7"),
    ),
    written(
      "integer rule on a header rejects a decimal",
      false,
      count,
      "",
      header=("X-Total", "7.5"),
    ),
    written(
      "number rules in XML",
      true,
      shelf,
      "<shelf id='22'><price>3</price></shelf>",
      media="application/xml",
    ),
    written(
      "number rules in XML reject words",
      false,
      shelf,
      "<shelf id='x'><price>3</price></shelf>",
      media="application/xml",
    ),
    written(
      "shorter XML list",
      true,
      books,
      "<shelf><book><title>B</title></book></shelf>",
      media="application/xml",
    ),
    written(
      "XML list item without a child",
      false,
      books,
      "<shelf><book><title>B</title></book><book><title>C</title></book><book/></shelf>",
      media="application/xml",
    ),
    written("undeclared text", true, plain, "OK", media="text/plain"),
    written(
      "undeclared text in another type",
      false,
      plain,
      "OK",
      media="text/html",
    ),
    written(
      "undeclared XML",
      true,
      markup,
      "<shelf>\n  <id>1</id>\n</shelf>",
      media="text/xml",
    ),
    written(
      "undeclared JSON sent as text",
      false,
      note,
      "{\"id\":1}",
      media="text/plain",
    ),
    written("text rule needs a body", false, any_text, "", media="text/plain"),
    written(
      "state parameters fill the request",
      true,
      note,
      "{\"id\":1}",
      path="/written/loans/1",
      target="/written/loans/7",
      generators=loan,
      states=[
        { "name": "a loan", "params": { "id": 3 } },
        { "name": "a renewed loan", "params": { "id": 7 } },
      ],
    ),
    written(
      "state parameters with a changed body",
      false,
      note,
      "{\"id\":2}",
      path="/written/loans/1",
      target="/written/loans/8",
      generators=loan,
      states=[{ "name": "a loan", "params": { "id": 8 } }],
    ),
    written(
      "null and empty optional fields",
      true,
      unused,
      "{\"id\":1}",
      generators=nothing,
      states=bare,
    ),
    written(
      "null and empty optional fields with a changed body",
      false,
      unused,
      "{\"id\":2}",
      generators=nothing,
      states=bare,
    ),
    written(
      "XML rule with a position keeps the example",
      true,
      first,
      "<shelf><book>A</book></shelf>",
      media="application/xml",
    ),
    written(
      "XML rule with a position ignores no change",
      false,
      first,
      "<shelf><book>B</book></shelf>",
      media="application/xml",
    ),
  ]
}

///|
/// The hook returns nothing, so generators depend on the recorded parameters.
let state_path = "/written/state"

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
  let state_url = "http://127.0.0.1:" + port + state_path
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
      "providerStates": item.states,
      "request": { "method": "GET", "path": url, "generators": item.generators },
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
    "--state",
    state_url,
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
      port, "--no-colour", "--json", report, "--state-change-url", state_url,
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
