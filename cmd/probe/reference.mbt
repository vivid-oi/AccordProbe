///|
/// Check a one-to-one correspondence before reporting any successful outcome.
fn verify_rows(
  names : Array[String],
  report : Json,
  code : Int32,
) -> Json raise {
  guard report
    is {
      "interactionResults": Array(rows),
      "result": verdict,
      "errors": Array(errors),
      ..
    } &&
    rows.length() == names.length() else {
    fail("incomplete Pact Verifier report")
  }
  let counts : Map[String, Int32] = Map([])
  for name in names {
    counts[name] = counts.get(name).unwrap_or(0) + 1
  }
  let results : Array[Json] = []
  let mut failed = 0
  for row in rows {
    guard row is { "description": String(name), "result": String(r), .. } &&
      (r == "OK" || r == "Error") &&
      counts.get(name).unwrap_or(0) > 0 else {
      fail("unknown or extra reference outcome")
    }
    counts[name] -= 1
    if r == "Error" {
      failed += 1
    }
    results.push({ "description": name, "result": r })
  }
  guard verdict == Json(failed == 0) &&
    code == (if failed == 0 { 0 } else { 1 }) &&
    errors.is_empty() == (failed == 0) else {
    fail("inconsistent Pact Verifier report")
  }
  for error in errors {
    guard error is { "mismatch": { "type": "mismatches", .. }, .. } else {
      fail("Pact Verifier execution error, check state and provider endpoints")
    }
  }
  {
    "engine": "Pact Verifier v1.5.2",
    "interactions": Json(results),
    "failed": failed,
  }
}

///|
async fn reference(args : Array[String]) -> Int32 {
  guard args.length() >= 5 else { fail("expected contract, host and port") }
  let host = args[3]
  let port = args[4]
  guard re"^[a-zA-Z0-9][a-zA-Z0-9.\-]*$".execute(host) is Some(_) &&
    re"^[1-9][0-9]{0,4}$".execute(port) is Some(_) &&
    (port.length() < 5 || port.lexical_compare("65535") <= 0) else {
    fail("invalid host or port")
  }
  let source = read_source(args[2])
  let doc = @accordprobe.parse_json(source)
  guard doc is Object(root) &&
    root.get("metadata")
    is Some({ "pactSpecification": { "version": "3.0.0", .. }, .. }) else {
    fail("expected Pact V3 metadata")
  }
  let items = match (root.get("interactions"), root.get("messages")) {
    (Some(Array(rows)), None) => rows
    (None, Some(Array(rows))) => rows
    _ => fail("expected either interactions or messages")
  }
  guard !items.is_empty() else { fail("empty contract") }
  let names = []
  for i, item in items {
    guard item is { "description": String(name), .. } && !name.is_empty() else {
      fail("missing description at index \{i}")
    }
    names.push(name)
  }
  let cli = @env.get_env_var("ACCORDPROBE_PACT_CLI").unwrap_or(
    "examples/pact-js/node_modules/@pact-foundation/pact-cli/bin/pact.js",
  )
  guard @fs.exists(cli[:]) && !cli.has_prefix("-") else {
    fail(
      "install Pact CLI with npm ci --prefix examples/pact-js or set ACCORDPROBE_PACT_CLI",
    )
  }
  let env : Map[String, String] = { "PACT_DO_NOT_TRACK": "true" }
  for
    key in [
      "PATH", "Path", "SystemRoot", "SYSTEMROOT", "TEMP", "TMP", "TMPDIR", "HOME",
      "USERPROFILE", "PATHEXT", "ComSpec",
    ] {
    if @env.get_env_var(key) is Some(value) {
      env[key] = value
    }
  }
  let params = [
    cli, "verifier", "--hostname", host, "--port", port, "--no-colour",
  ]
  let mut i = 5
  let mut https = false
  let seen : Map[String, Bool] = Map([])
  while i < args.length() {
    let opt = args[i]
    guard !seen.contains(opt) else { fail("duplicate option") }
    seen[opt] = true
    i += 1
    if opt == "--https" {
      https = true
      continue
    }
    guard args.get(i) is Some(v) &&
      !v.to_array().any(c => c <= ' ' || c == '\\' || c == '#' || c == '@') else {
      fail("invalid reference option")
    }
    i += 1
    if opt == "--state" && (v.has_prefix("http://") || v.has_prefix("https://")) {
      params.push("--state-change-url")
      params.push(v)
      params.push("--state-change-teardown")
    } else if opt == "--base" && v.has_prefix("/") && !v.has_prefix("//") {
      params.push("--base-path")
      params.push(v)
    } else {
      fail("expected --state URL, --base PATH or --https")
    }
  }

  params.push("--transport")
  params.push(if https { "https" } else { "http" })
  let version = @shell.Cmd(
    "node",
    [cli, "verifier", "--version"],
    env~,
    inherit_env=false,
  ).output()
  guard version.exit_code() == 0 &&
    version.stdout().split("\n").any(line => line.trim().has_suffix(": v1.5.2")) else {
    fail("expected Pact Verifier v1.5.2")
  }
  let dir = @fs.tmpdir(prefix="accordprobe-v3-")
  let pact = dir + "/input.json"
  let report = dir + "/result.json"
  defer @async.protect_from_cancel(async fn() {
    for f in [pact, report] {
      if @fs.exists(f[:]) {
        @fs.remove(f[:])
      }
    }
    @fs.rmdir(dir[:])
  })
  @fs.write_file(pact[:], source)
  params.push("--file")
  params.push(pact)
  params.push("--json")
  params.push(report)
  let result = @shell.Cmd("node", params, env~, inherit_env=false).output()
  guard @fs.exists(report[:]) else {
    fail("no Pact Verifier report, check provider and CLI configuration")
  }
  let data = @json.parse(read_source(report))
  let output = verify_rows(names, data, result.exit_code())
  @stdio.stdout.write(output.stringify() + "\n")
  result.exit_code()
}
