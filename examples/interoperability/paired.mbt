///|
/// Use the interaction description as a stable join key. Neither execution
/// order nor the verifier's top-level failure status proves per-case agreement.
async fn paired(
  moon : String,
  node : String,
  path : String,
  report : String,
  port : String,
  values : Map[String, String],
) -> Unit {
  let items : Array[Json] = []
  let expected : Map[String, Bool] = Map([])
  for i in 0..<100 {
    let url = "/generated/" + i.to_string()
    let label = "case-" + i.to_string()
    let ok = i % 2 == 0
    let n = 17 + i * 31
    let (sample, rule, actual) : (Json, Json, Json) = match i / 2 % 5 {
      0 =>
        (
          Json(n),
          { "match": "integer" },
          if ok {
            Json(n + 1)
          } else {
            Json(n.to_string())
          },
        )
      1 =>
        (
          Json("sku-42"),
          { "match": "regex", "regex": "^sku-[0-9]+$" },
          Json(if ok { "sku-" + n.to_string() } else { "sku-x" }),
        )
      2 =>
        (
          Json(true),
          { "match": "type" },
          if ok {
            Json(false)
          } else {
            Json(0)
          },
        )
      3 =>
        (
          Json(n),
          { "match": "number" },
          if ok {
            Json(n.to_double() + 0.5)
          } else {
            Json(false)
          },
        )
      _ =>
        (
          Json("red"),
          { "match": "type" },
          if ok {
            Json("blue")
          } else {
            Json(n)
          },
        )
    }
    let body : Json = { "value": actual, "sequence": n }
    values[url] = body.stringify()
    expected[label] = ok
    items.push({
      "description": label,
      "request": { "method": "GET", "path": url },
      "response": {
        "status": 200,
        "headers": { "Content-Type": "application/json" },
        "body": { "value": sample, "sequence": n },
        "matchingRules": { "body": { "$.value": { "matchers": [rule] } } },
      },
    })
  }
  let pact : Json = {
    "consumer": { "name": "generated" },
    "provider": { "name": "paired" },
    "interactions": Json(items),
    "metadata": { "pactSpecification": { "version": "3.0.0" } },
  }
  @fs.write_file(path[:], pact.stringify())
  let result = @shell.Cmd(moon, [
    "run",
    "--target",
    "wasm",
    "cmd/probe",
    "--",
    "--http",
    path,
    "http://127.0.0.1:" + port,
  ]).output()
  guard result.exit_code() == 1 &&
    @json.parse(result.stdout()) is { "interactions": Array(probe_rows), .. } &&
    probe_rows.length() == 100 else {
    fail("extended CLI: " + result.stderr() + result.stdout())
  }
  let observed = Map([])
  for item in probe_rows {
    guard item
      is {
        "description": String(name),
        "errors": [],
        "mismatches": Array(diffs),
        ..
      } &&
      !observed.contains(name) else {
      fail("invalid probe_rows result " + item.stringify())
    }
    observed[name] = diffs.is_empty()
    if !diffs.is_empty() {
      guard diffs is [{ "path": "/body/value", .. }] else {
        fail(name + ": unexpected mismatch")
      }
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
    is { "interactionResults": Array(rows), "errors": Array(errors), .. } &&
    rows.length() == 100 &&
    errors.length() == 50 else {
    fail("reference batch failed " + other.stderr())
  }
  for row in rows {
    guard row is { "description": String(label), "result": String(outcome), .. } &&
      expected.get(label) is Some(ok) else {
      fail("unknown reference interaction")
    }
    if observed.get(label) != Some(ok) ||
      outcome != (if ok { "OK" } else { "Error" }) {
      for item in items {
        if item
          is {
            "description": String(name),
            "request": { "path": String(url), .. },
            ..
          } &&
          name == label {
          fail(
            "isolated divergent interaction: " +
            item.stringify() +
            " actual body: " +
            values[url],
          )
        }
      }
      fail("missing replay " + label)
    }
    expected.remove(label)
  }
  assert_true(expected.is_empty())
  println("100 paired interactions agreed (50 positive, 50 negative)")
}
