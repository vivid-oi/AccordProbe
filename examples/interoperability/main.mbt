///|
let reference_cli = "examples/pact-js/node_modules/@pact-foundation/pact-cli/bin/pact.js"

///|
priv struct Example {
  name : String
  request : Json
  response : Json
  actual_path : String
  status : Int32
  content_type : String
  body : String
  mismatch_path : String?
}

///|
fn Example::pact(self : Example) -> String {
  let document : Json = {
    "consumer": { "name": "differential-consumer" },
    "provider": { "name": "differential-provider" },
    "metadata": { "pactSpecification": { "version": "3.0.0" } },
    "interactions": [
      {
        "description": self.name,
        "request": self.request,
        "response": self.response,
      },
    ],
  }
  document.stringify()
}

///|
fn examples() -> Array[Example] {
  let list : Json = {
    "status": 200,
    "body": { "items": [{ "id": 1 }] },
    "matchingRules": {
      "body": {
        "$.items": { "matchers": [{ "match": "type", "min": 1, "max": 2 }] },
        "$.items[*]": { "matchers": [{ "match": "type" }] },
      },
    },
  }
  let dictionary : Json = {
    "status": 200,
    "body": { "sample": 42 },
    "matchingRules": {
      "body": {
        "$": { "combine": "AND", "matchers": [{ "match": "values" }] },
        "$.*": { "combine": "AND", "matchers": [{ "match": "type" }] },
      },
    },
  }
  let list_request : Json = { "method": "GET", "path": "/list" }
  [
    {
      name: "map values permit new keys",
      request: list_request,
      response: dictionary,
      actual_path: "/list",
      status: 200,
      content_type: "application/json",
      body: "{\"other\":1,\"extra\":2}",
      mismatch_path: None,
    },
    {
      name: "map values validate every new key",
      request: list_request,
      response: dictionary,
      actual_path: "/list",
      status: 200,
      content_type: "application/json",
      body: "{\"other\":1,\"extra\":false}",
      mismatch_path: Some("/body/extra"),
    },
    {
      name: "omitted body accepts empty 204",
      request: { "method": "GET", "path": "/empty" },
      response: { "status": 204 },
      actual_path: "/empty",
      status: 204,
      content_type: "",
      body: "",
      mismatch_path: None,
    },
    {
      name: "explicit null matches JSON null",
      request: { "method": "GET", "path": "/null" },
      response: { "status": 200, "body": { "value": null } },
      actual_path: "/null",
      status: 200,
      content_type: "application/json",
      body: "{\"value\":null}",
      mismatch_path: None,
    },
    {
      name: "absent response fails required JSON",
      request: { "method": "GET", "path": "/absent" },
      response: { "status": 200, "body": { "value": null } },
      actual_path: "/absent",
      status: 200,
      content_type: "application/json",
      body: "",
      mismatch_path: Some("/body"),
    },
    {
      name: "scalar response field can differ in value at the same type",
      request: { "method": "GET", "path": "/look" },
      response: {
        "status": 200,
        "body": { "id": 7 },
        "matchingRules": {
          "body": { "$.id": { "matchers": [{ "match": "type" }] } },
        },
      },
      actual_path: "/look",
      status: 200,
      content_type: "application/json",
      body: "{\"id\":9}",
      mismatch_path: None,
    },
    {
      name: "array minimum boundary",
      request: list_request,
      response: list,
      actual_path: "/list",
      status: 200,
      content_type: "application/json",
      body: "{\"items\":[{\"id\":8}]}",
      mismatch_path: None,
    },
    {
      name: "array maximum boundary",
      request: list_request,
      response: list,
      actual_path: "/list",
      status: 200,
      content_type: "application/json",
      body: "{\"items\":[{\"id\":8},{\"id\":9}]}",
      mismatch_path: None,
    },
    {
      name: "array below minimum",
      request: list_request,
      response: list,
      actual_path: "/list",
      status: 200,
      content_type: "application/json",
      body: "{\"items\":[]}",
      mismatch_path: Some("/body/items"),
    },
    {
      name: "array above maximum",
      request: list_request,
      response: list,
      actual_path: "/list",
      status: 200,
      content_type: "application/json",
      body: "{\"items\":[{\"id\":1},{\"id\":2},{\"id\":3}]}",
      mismatch_path: Some("/body/items"),
    },
    {
      name: "UTF-8 media parameter is case insensitive",
      request: { "method": "GET", "path": "/media" },
      response: {
        "status": 200,
        "headers": { "Content-Type": "application/json; charset=utf-8" },
        "body": { "ok": true },
      },
      actual_path: "/media",
      status: 200,
      content_type: "application/json; charset=UTF-8",
      body: "{\"ok\":true}",
      mismatch_path: None,
    },
    {
      name: "missing required charset",
      request: { "method": "GET", "path": "/media" },
      response: {
        "status": 200,
        "headers": { "Content-Type": "application/json; charset=utf-8" },
        "body": { "ok": true },
      },
      actual_path: "/media",
      status: 200,
      content_type: "application/json",
      body: "{\"ok\":true}",
      mismatch_path: Some("/headers/content-type"),
    },
    {
      name: "repeated query values preserve order and escaping",
      request: {
        "method": "GET",
        "path": "/search",
        "query": { "tag": ["first+value", "a&b"] },
      },
      response: { "status": 200, "body": { "ok": true } },
      actual_path: "/search?tag=first%2Bvalue&tag=a%26b",
      status: 200,
      content_type: "application/json",
      body: "{\"ok\":true}",
      mismatch_path: None,
    },
  ]
}

///|
fn scalar_examples() -> Array[Example] raise {
  let regex = @accordprobe.parse_json(
    (
      #|{"status":200,"body":{"value":"ORD-123"},"matchingRules":{"body":{"$.value":{"matchers":[{"match":"regex","regex":"^ORD-[0-9]{3}$"}]}}}}
    ),
  )
  let decimal = @accordprobe.parse_json(
    (
      #|{"status":200,"body":{"value":1.25},"matchingRules":{"body":{"$.value":{"matchers":[{"match":"decimal"}]}}}}
    ),
  )
  let integer = @accordprobe.parse_json(
    (
      #|{"status":200,"body":{"value":1},"matchingRules":{"body":{"$.value":{"matchers":[{"match":"integer"}]}}}}
    ),
  )
  let choice = @accordprobe.parse_json(
    (
      #|{"status":200,"body":{"value":"paid"},"matchingRules":{"body":{"$.value":{"matchers":[{"match":"regex","regex":"paid|open|open-[a-z]+"}]}}}}
    ),
  )
  let identifier = @accordprobe.parse_json(
    (
      #|{"status":200,"body":{"value":1234567890123456789},"generators":{"body":{"$.value":{"type":"RandomInt"}}}}
    ),
  )
  let literal = @accordprobe.parse_json(
    (
      #|{"status":200,"body":{"value":1.250}}
    ),
  )
  [
    scalar_example(
      "regex passes another valid order ID",
      regex,
      "\"ORD-456\"",
      None,
    ),
    scalar_example(
      "regex rejects a non-matching order ID",
      regex,
      "\"ORD-45A\"",
      Some("/body/value"),
    ),
    scalar_example(
      "regex tries every alternative against the whole value",
      choice,
      "\"open-late\"",
      None,
    ),
    scalar_example(
      "regex rejects a partial match",
      choice,
      "\"unpaid\"",
      Some("/body/value"),
    ),
    scalar_example(
      "response generators leave a 19-digit identifier as the expectation",
      identifier,
      "1234567890123456789",
      None,
    ),
    scalar_example(
      "19-digit identifiers differ by one",
      identifier,
      "1234567890123456788",
      Some("/body/value"),
    ),
    scalar_example("decimal matches an exponent token", decimal, "2e0", None),
    scalar_example(
      "decimal rejects an integer token",
      decimal,
      "2",
      Some("/body/value"),
    ),
    scalar_example(
      "integer rejects a decimal token",
      integer,
      "2.0",
      Some("/body/value"),
    ),
    scalar_example(
      "literal equality ignores decimal trailing zeros",
      literal,
      "1.25",
      None,
    ),
    scalar_example(
      "literal equality detects a changed decimal",
      literal,
      "1.26",
      Some("/body/value"),
    ),
  ]
}

///|
fn scalar_example(
  name : String,
  response : Json,
  actual : String,
  mismatch_path : String?,
) -> Example {
  {
    name,
    response,
    mismatch_path,
    request: { "method": "GET", "path": "/scalar" },
    actual_path: "/scalar",
    status: 200,
    content_type: "application/json",
    body: "{\"value\":" + actual + "}",
  }
}

///|
async fn run_probe(
  moon : String,
  path : String,
  origin : String,
  label : String,
  mismatch_path : String?,
) -> Unit {
  let result = @shell.Cmd(moon, [
    "run", "--target", "wasm", "cmd/probe", "--", path, origin,
  ]).output()
  let expected = if mismatch_path is Some(_) { 1 } else { 0 }
  if result.exit_code() != expected {
    fail(
      label +
      ": AccordProbe exit " +
      result.exit_code().to_string() +
      "\n" +
      result.stdout() +
      result.stderr(),
    )
  }
  guard @json.parse(result.stdout())
    is [{ "errors": [], "mismatches": Array(diffs), .. }] else {
    fail(label + ": invalid AccordProbe report: " + result.stdout())
  }
  match mismatch_path {
    None => assert_true(diffs.is_empty())
    Some(path) =>
      assert_true(
        diffs.any(diff => diff is { "path": String(p), .. } && p == path),
      )
  }
}

///|
async fn run_reference(
  node : String,
  path : String,
  report_path : String,
  port : String,
  label : String,
  description : String,
  expect_mismatch : Bool,
) -> Unit {
  // Erase any previous report so a crash cannot be mistaken for a mismatch.
  if @fs.exists(report_path[:]) {
    @fs.remove(report_path[:])
  }
  let result = @shell.Cmd(
    node,
    [
      reference_cli, "verifier", "--file", path, "--hostname", "127.0.0.1", "--port",
      port, "--no-colour", "--json", report_path,
    ],
    env={ "PACT_DO_NOT_TRACK": "true" },
  ).output()
  let expected = if expect_mismatch { 1 } else { 0 }
  if result.exit_code() != expected || !@fs.exists(report_path[:]) {
    fail(
      label +
      ": Pact Verifier exit " +
      result.exit_code().to_string() +
      "\n" +
      result.stdout() +
      result.stderr(),
    )
  }
  let report = @json.parse(@fs.read_file(report_path[:]).text())
  guard report
    is {
      "result": verdict,
      "interactionResults": [
        { "description": String(name), "result": String(outcome), .. },
      ],
      "errors": Array(errors),
      ..
    } &&
    verdict == Json(!expect_mismatch) &&
    name == description &&
    outcome == (if expect_mismatch { "Error" } else { "OK" }) &&
    errors.length() == expected else {
    fail(label + ": unexpected Pact Verifier report: " + report.stringify())
  }
}

///|
async fn main {
  let args = @env.args()
  let moon = args.get(1).unwrap_or("moon")
  let node = args.get(2).unwrap_or("node")
  let version = @shell.Cmd(node, [reference_cli, "verifier", "--version"], env={
    "PACT_DO_NOT_TRACK": "true",
  }).output()
  if version.exit_code() != 0 || !version.stdout().contains("v1.5.2") {
    fail(
      "expected Pact Verifier v1.5.2. Run npm ci --prefix examples/pact-js\n" +
      version.stdout() +
      version.stderr(),
    )
  }
  let dir = @fs.tmpdir(prefix="accordprobe-interop-")
  let generated = dir + "/pact-js-orders-ui-moonbit-orders-api.json"
  let message = dir + "/billing-order-events.json"
  let scratch = dir + "/differential.json"
  let reference_report = dir + "/reference-report.json"
  defer @async.protect_from_cancel(async fn() {
    for file in [generated, message, scratch, reference_report] {
      if @fs.exists(file[:]) {
        @fs.remove(file[:])
      }
    }
    @fs.rmdir(dir[:])
  })
  let consumer = @shell.Cmd(
    node,
    ["--test", "examples/pact-js/consumer.test.cjs"],
    env={ "ACCORDPROBE_PACT_DIR": dir, "PACT_DO_NOT_TRACK": "true" },
  ).output()
  if consumer.exit_code() != 0 {
    fail("Pact JS consumer test:\n" + consumer.stdout() + consumer.stderr())
  }
  let mut paid = false
  let diffs = @accordprobe.verify_messages(@fs.read_file(message[:]).text(), action => {
    match action {
      Prepare("an order is paid", _) => {
        paid = true
        ""
      }
      Release("an order is paid", _) => {
        paid = false
        ""
      }
      Produce("order paid") if paid =>
        (
          #|{"contents":{"id":42,"state":"paid"},"metadata":{"contentType":"application/json","topic":"orders"}}
        )
      _ => fail("unexpected message action")
    }
  })
  assert_eq(diffs, [])
  assert_false(paid)
  println("Pact JS asynchronous message verified")
  // Compile the raw generated file without adapting any fields.
  let plan = @accordprobe.compile(@fs.read_file(generated[:]).text())
  assert_eq(plan.count(), 1)
  let server = @wire.Server::Server(@socket.Addr::parse("127.0.0.1:0"))
  defer server.close()
  let port = server.addr.port().to_string()
  let origin = "http://127.0.0.1:" + port
  let mut deliveries = 0
  let actions = []
  let mut requests = 0
  let replies : Map[String, Reply] = Map([])
  let mut unexpected = 0
  let mut current = {
    name: "generated contract agrees",
    request: Json::empty_object(),
    response: Json::empty_object(),
    actual_path: "/orders/7",
    status: 200,
    content_type: "application/json",
    body: "{\"id\":42,\"state\":\"paid\"}",
    mismatch_path: None,
  }
  @async.with_task_group(async fn(group) {
    let listener = group.spawn(async fn() {
      server.run_forever(async fn(request, body, connection) {
        if request.meth == Post && request.path == "/states" {
          guard body.read_all().json()
            is { "action": String(action), "state": "an order is paid", .. } else {
            fail("state payload")
          }
          actions.push(action)
          connection.send_response(200, "ok")
          connection.write("{}")
          connection.end_response()
          return
        }
        if request.meth == Post && request.path == "/" {
          actions.push("produce")
          guard body.read_all().json() is { "description": "order paid", .. } else {
            fail("missing delivery description")
          }
          deliveries += 1
          connection.send_response(
            200,
            "ok",
            extra_headers=Map([
              (
                @wire.CaseInsensitiveString("content-type"),
                "application/json; charset=utf-8",
              ),
              // {"topic":"orders"}
              (
                @wire.CaseInsensitiveString("pact-message-metadata"),
                "eyJ0b3BpYyI6Im9yZGVycyJ9",
              ),
            ]),
          )
          connection.write(
            if deliveries == 2 {
              "{\"id\":42,\"state\":\"cancelled\"}"
            } else {
              "{\"id\":42,\"state\":\"paid\"}"
            },
          )
          connection.end_response()
          return
        }
        if request.path == state_path {
          ignore(body.read_all())
          connection.send_response(200, "ok")
          connection.end_response()
          return
        }
        if replies.get(request.path) is Some(reply) {
          let received = body.read_all().text()
          let headers : @wire.Headers = Map([
            (@wire.CaseInsensitiveString("content-type"), reply.media),
          ])
          if reply.header is Some((name, value)) {
            headers[@wire.CaseInsensitiveString(name)] = value
          }
          connection.send_response(
            if received == reply.request {
              200
            } else {
              400
            },
            "paired",
            extra_headers=headers,
          )
          if !reply.body.is_empty() {
            connection.write(reply.body)
          }
          connection.end_response()
          return
        }
        requests += 1
        if request.meth != Get || request.path != current.actual_path {
          unexpected += 1
          connection.send_response(404, "Unexpected request")
          connection.end_response()
          return
        }
        let headers : @wire.Headers = Map([])
        if !current.content_type.is_empty() {
          headers[@wire.CaseInsensitiveString("Content-Type")] = current.content_type
        }
        connection.send_response(
          current.status,
          "Example response",
          extra_headers=headers,
        )
        if !current.body.is_empty() {
          connection.write(current.body)
        }
        connection.end_response()
      })
    })
    defer listener.cancel()
    run_probe(moon, generated, origin, current.name, None)
    run_reference(
      node,
      generated,
      reference_report,
      port,
      current.name,
      "a request for order seven",
      false,
    )
    current = {
      ..current,
      name: "generated contract catches regression",
      body: "{\"id\":42,\"state\":\"cancelled\"}",
    }
    run_probe(moon, generated, origin, current.name, Some("/body/state"))
    run_reference(
      node,
      generated,
      reference_report,
      port,
      current.name,
      "a request for order seven",
      true,
    )
    assert_eq(requests, 4)
    check_bridge(moon, generated, port, 1)
    current = { ..current, body: "{\"id\":42,\"state\":\"paid\"}", }
    check_bridge(moon, generated, port, 0)
    assert_eq(requests, 6)
    println("reference HTTP: regression and recovery verified")
    for code in [0, 1, 0] {
      check_bridge(moon, message, port, code, state=true)
    }
    assert_eq(deliveries, 3)
    assert_eq(actions, [
      "setup", "produce", "teardown", "setup", "produce", "teardown", "setup", "produce",
      "teardown",
    ])
    println("reference messages: verified 0/1/0")
    let delivered = @shell.Cmd(moon, [
      "run",
      "--target",
      "wasm",
      "cmd/probe",
      "--",
      "--messages",
      message,
      origin + "/",
    ]).output()
    guard delivered.exit_code() == 0 else {
      fail("message with a charset: " + delivered.stderr() + delivered.stdout())
    }
    assert_eq(deliveries, 4)
    println("message with a charset: agreed")
    assert_eq(unexpected, 0)
    println(
      "Pact JS generated a V3 contract that passed with the MoonBit provider and detected a changed state.",
    )
    for example in examples() + scalar_examples() {
      current = example
      @fs.write_file(scratch[:], example.pact())
      let before = requests
      run_probe(moon, scratch, origin, example.name, example.mismatch_path)
      assert_eq(requests, before + 1)
      run_reference(
        node,
        scratch,
        reference_report,
        port,
        example.name,
        example.name,
        example.mismatch_path is Some(_),
      )
      assert_eq(requests, before + 2)
      assert_eq(unexpected, 0)
      println(example.name + ": agreed")
    }
    paired(moon, node, scratch, reference_report, port, replies)
    written_batch(moon, node, scratch, reference_report, port, replies)
    current = {
      name: "charset parameter name case",
      request: { "method": "GET", "path": "/media" },
      response: {
        "status": 200,
        "headers": { "Content-Type": "application/json; charset=utf-8" },
        "body": { "ok": true },
      },
      actual_path: "/media",
      status: 200,
      content_type: "application/json; Charset=UTF-8",
      body: "{\"ok\":true}",
      mismatch_path: Some("/headers/content-type"),
    }
    @fs.write_file(scratch[:], current.pact())
    let before = requests
    run_probe(moon, scratch, origin, current.name, current.mismatch_path)
    run_reference(
      node,
      scratch,
      reference_report,
      port,
      current.name,
      current.name,
      true,
    )
    assert_eq(requests, before + 2)
    assert_eq(unexpected, 0)
    println(current.name + ": agreed")
  })
}

///|
async fn check_bridge(
  moon : String,
  path : String,
  port : String,
  expected : Int32,
  state~ : Bool = false,
) -> Unit {
  let args = [
    "run", "--target", "wasm", "cmd/probe", "--", "--reference", path, "127.0.0.1",
    port,
  ]
  if state {
    args.push("--state")
    args.push("http://127.0.0.1:" + port + "/states")
  }
  let result = @shell.Cmd(moon, args).output()
  guard result.exit_code() == expected &&
    @json.parse(result.stdout()) is { "failed": n, "interactions": [_], .. } &&
    n == Json(expected) else {
    fail("reference execution failed: " + result.stderr() + result.stdout())
  }
}
