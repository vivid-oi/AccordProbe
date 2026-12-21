///|
// Self-contained loopback integration: the probe reads the real on-disk Pact,
// a separate CLI process talks to this server, and state is checked after exit.
async fn main {
  let args = @env.args()
  let moon = if args.length() > 1 { args[1] } else { "moon" }
  let target = if args.length() > 2 { args[2] } else { "wasm" }
  let contract = @accordprobe.compile(
    @fs.read_file("examples/order.pact.json").text(),
  )
  let server = @wire.Server::Server(@socket.Addr::parse("127.0.0.1:0"))
  defer server.close()
  let origin = "http://127.0.0.1:" + server.addr.port().to_string()
  let mut ready = false
  let mut broken = false
  let mut wrong_media_type = false
  let mut malformed = false
  let mut oversized = false
  let mut invalid_utf8 = false
  let mut fail_setup = false
  let mut fail_cleanup = false
  let mut setups = 0
  let mut cleanups = 0
  let mut requests = 0
  let mut creations = 0
  let mut readiness_requests = 0
  let invoice_log = []
  let mut invoice_mode = 0
  let search_targets : Array[String] = []
  @async.with_task_group(async fn(group) {
    let task = group.spawn(async fn() {
      server.run_forever(
        async fn(request, body, connection) {
          let mut code = 200
          let mut text = "{}"
          let mut media_type = "application/json"
          if request.path == "/invoice-state" && request.meth == Post {
            guard body.read_all().json()
              is { "state": "draft invoice", "action": String(phase), .. } else {
              fail("invoice hook")
            }
            invoice_log.push(phase)
            text = if invoice_mode == 2 {
              "{\"id\":\"bad?path\"}"
            } else {
              "{\"id\":73}"
            }
          } else if request.path == "/invoice/73" && request.meth == Put {
            invoice_log.push("upload")
            guard body.read_all().binary() == b"\x00\x01\xff" else {
              fail("invoice bytes")
            }
            connection.send_response(
              200,
              "ok",
              extra_headers=Map([
                (
                  @wire.CaseInsensitiveString("content-type"),
                  "application/octet-stream",
                ),
              ]),
            )
            connection.write(
              if invoice_mode == 1 {
                b"\x00\x01\xfe"
              } else {
                b"\x00\x01\xff"
              },
            )
            connection.end_response()
            return
          } else if request.path == "/message" && request.meth == Post {
            guard body.read_all().json()
              is {
                "description": "order paid",
                "providerStates": [{ "name": "paid", .. }],
                ..
              } else {
              fail("message POST")
            }
            connection.send_response(
              200,
              "ok",
              extra_headers=Map([
                (
                  @wire.CaseInsensitiveString("content-type"),
                  "application/json",
                ),
                (
                  @wire.CaseInsensitiveString("pact-message-metadata"),
                  "eyJ0b3BpYyI6Im9yZGVycyJ9",
                ),
              ]),
            )
            connection.write(
              if broken {
                "{\"id\":9,\"state\":\"void\"}"
              } else {
                "{\"id\":9,\"state\":\"paid\"}"
              },
            )
            connection.end_response()
            return
          } else if request.path == "/cookies" && request.meth == Get {
            connection.send_response(200, "ok", cookies=[
              @wire.Cookie::Cookie(
                "a",
                "1",
                expires_raw="Wed, 21 Oct 2037 07:28:00 GMT",
              ),
              @wire.Cookie::Cookie("b", "2", http_only=true),
            ])
            connection.end_response()
            return
          } else if request.path == "/wire" && request.meth == Patch {
            guard body.read_all().json() is { "n": Number(5.0, ..), .. } &&
              request.headers.get(@wire.CaseInsensitiveString("x-test")) ==
              Some("ok") else {
              fail("wire payload")
            }
            text = "{\"n\":6}"
          } else if request.path == "/state" && request.meth == Post {
            let data = body.read_all().json()
            guard data
              is {
                "state": String("order exists"),
                "params": { "id": Number(7.0, ..), .. },
                "action": String(action),
                ..
              } else {
              fail("hook payload")
            }
            if action == "setup" {
              ready = true
              setups += 1
              if fail_setup {
                code = 500
              }
            } else if action == "teardown" {
              ready = false
              cleanups += 1
              if fail_cleanup {
                code = 500
              }
            } else {
              fail("unexpected hook action")
            }
          } else if request.path == "/orders/7" && request.meth == Get {
            requests += 1
            if !ready {
              code = 404
            }
            text = if oversized {
              String::from_array(Array::make(1000001, 'x'))
            } else if malformed {
              "{"
            } else if broken {
              "{\"id\":\"7\",\"state\":\"paid\",\"tags\":[\"online\"]}"
            } else {
              "{\"id\":9,\"state\":\"paid\",\"tags\":[\"online\"]}"
            }
          } else if request.path == "/orders?mode=preview" &&
            request.meth == Post {
            creations += 1
            let media_type = request.headers.get(
              @wire.CaseInsensitiveString("content-type"),
            )
            let payload = body.read_all().json()
            let valid : Json = {
              "sku": "tea-🍵",
              "quantity": 2,
              "notes": ["no sugar", null],
            }
            if ready &&
              media_type == Some("application/json") &&
              payload == valid {
              code = 201
              text = if broken {
                "{\"created\":false}"
              } else {
                "{\"created\":true}"
              }
            } else {
              code = 422
            }
          } else if request.path == "/recent-orders" && request.meth == Get {
            text = if broken {
              "{\"orders\":[]}"
            } else {
              "{\"orders\":[{\"id\":9,\"status\":\"paid\"},{\"id\":10,\"status\":\"pending\"}]}"
            }
          } else if request.path == "/ready" && request.meth == Get {
            readiness_requests += 1
            connection.send_response(
              if broken {
                200
              } else {
                204
              },
              "Readiness",
            )
            connection.end_response()
            return
          } else if request.path.has_prefix("/search") && request.meth == Get {
            search_targets.push(request.path)
            media_type = if wrong_media_type {
              "application/json"
            } else {
              "Application/JSON; charset=\"UTF-8\""
            }
            if request.path !=
              "/search?empty=&q=%E4%B8%AD%E6%96%87%20%2B&tag=a%26b&tag=second" {
              code = 422
            }
            text = if broken { "{\"ok\":false}" } else { "{\"ok\":true}" }
          } else {
            code = 404
          }
          connection.send_response(
            code,
            "probe fixture",
            extra_headers=Map([
              (@wire.CaseInsensitiveString("content-type"), media_type),
            ]),
          )
          if invalid_utf8 && request.path == "/orders/7" {
            connection.write(b"\xff")
          } else {
            connection.write(text)
          }
          connection.end_response()
        },
        allow_failure=true,
      )
    })
    defer task.cancel()
    for mode in [0, 1, 2, 0] {
      invoice_mode = mode
      invoice_log.clear()
      let invoice = @shell.Cmd(moon, [
        "run",
        "--target",
        target,
        "cmd/probe",
        "--",
        "--http",
        "examples/dynamic.json",
        origin,
        "--state",
        origin + "/invoice-state",
      ]).output()
      assert_eq(
        invoice.exit_code(),
        mode,
        msg=invoice.stdout() + invoice.stderr(),
      )
      assert_eq(
        invoice_log,
        if mode == 2 {
          ["setup", "teardown"]
        } else {
          ["setup", "upload", "teardown"]
        },
      )
      if mode == 1 {
        assert_true(invoice.stdout().contains("byte 2"))
      }
    }
    for second in ["2", "3", "2"] {
      let cookie_case = @accordprobe.prepare_exchange(
        "{\"method\":\"GET\",\"path\":\"/cookies\"}",
        "{\"status\":200,\"headers\":{\"Set-Cookie\":[\"a=1; Expires=Wed, 21 Oct 2037 07:28:00 GMT\",\"b=\{second}; HttpOnly\"]}}",
      )
      assert_eq(@runner.replay(origin, cookie_case).is_empty(), second == "2")
    }
    let wire_case = @accordprobe.prepare_exchange(
      "{\"method\":\"PATCH\",\"path\":\"/wire\",\"headers\":{\"X-Test\":\"ok\"},\"body\":{\"n\":5}}",
      "{\"status\":200,\"body\":{\"n\":6}}",
    )
    assert_eq(@runner.replay(origin, wire_case), [])
    for invalid in [false, true, false] {
      broken = invalid
      let msg = @shell.Cmd(moon, [
        "run",
        "--target",
        target,
        "cmd/probe",
        "--",
        "--messages",
        "examples/paid-message.json",
        origin + "/message",
        "--format",
        "junit",
      ]).output()
      assert_eq(
        msg.exit_code(),
        if invalid {
          1
        } else {
          0
        },
        msg=msg.stdout() + msg.stderr(),
      )
      assert_eq(msg.stdout().contains("/messages/0/contents/state"), invalid)
    }
    let inspected = @shell.Cmd(moon, [
      "run", "--target", target, "cmd/probe", "--", "--inspect", "examples/create-order.pact.json",
    ]).output()
    assert_eq(inspected.exit_code(), 0)
    assert_true(
      @json.parse(inspected.stdout())
      is {
        "provider": String("orders-api"),
        "interactions": [
          {
            "method": String("POST"),
            "provider_states": [String("order exists")],
            ..
          },
        ],
        ..
      },
    )
    assert_eq(setups, 0)
    assert_eq(creations, 0)
    let before = requests
    assert_true(
      (Some(@runner.verify(contract, origin)) catch { _ => None }) is None,
    )
    assert_eq(requests, before)
    let good = @runner.verify(contract, origin, state_url=origin + "/state")
    assert_eq(good.exit_code(), 0)
    assert_true(!ready)
    broken = true
    let bad = @runner.verify(contract, origin, state_url=origin + "/state")
    assert_eq(bad.exit_code(), 1)
    assert_true(!ready)
    malformed = true
    assert_eq(
      @runner.verify(contract, origin, state_url=origin + "/state").exit_code(),
      2,
    )
    malformed = false
    oversized = true
    assert_eq(
      @runner.verify(contract, origin, state_url=origin + "/state").exit_code(),
      2,
    )
    assert_true(!ready)
    oversized = false
    invalid_utf8 = true
    assert_eq(
      @runner.verify(contract, origin, state_url=origin + "/state").exit_code(),
      2,
    )
    assert_true(!ready)
    invalid_utf8 = false
    fail_setup = true
    let sent_before = requests
    assert_eq(
      @runner.verify(contract, origin, state_url=origin + "/state").exit_code(),
      2,
    )
    assert_eq(requests, sent_before)
    assert_true(!ready)
    fail_setup = false
    fail_cleanup = true
    assert_eq(
      @runner.verify(contract, origin, state_url=origin + "/state").exit_code(),
      2,
    )
    fail_cleanup = false
    for changed in [false, true] {
      broken = changed
      let output = @shell.Cmd(moon, [
        "run",
        "--target",
        target,
        "cmd/probe",
        "--",
        "examples/order.pact.json",
        origin,
        origin + "/state",
      ]).output()
      assert_eq(output.exit_code(), if changed { 1 } else { 0 })
      guard @json.parse(output.stdout())
        is [{ "errors": [], "mismatches": Array(diffs), .. }] else {
        fail("CLI report: " + output.stdout() + output.stderr())
      }
      assert_eq(diffs.length(), if changed { 1 } else { 0 })
      assert_true(!ready)
    }
    let dir = @fs.tmpdir(prefix="accordprobe-input-")
    let invalid = dir + "/invalid.json"
    defer @async.protect_from_cancel(async fn() {
      @fs.remove(invalid[:])
      @fs.rmdir(dir[:])
    })
    @fs.write_file(invalid[:], b"\xff")
    let attempts = setups
    let inspect_failure = @shell.Cmd(moon, [
      "run", "--target", target, "cmd/probe", "--", "--inspect", invalid,
    ]).output()
    assert_eq(inspect_failure.exit_code(), 2)
    assert_eq(inspect_failure.stdout(), "")
    let refused = @shell.Cmd(moon, [
      "run",
      "--target",
      target,
      "cmd/probe",
      "--",
      invalid,
      origin,
      origin + "/state",
    ]).output()
    assert_eq(refused.exit_code(), 2)
    assert_eq(setups, attempts)
    let invalid_item = contract.interaction(0)
    guard invalid_item is Object(item) && item["request"] is Object(request) else {
      fail("fixture request")
    }
    request["query"] = { "q": [null] }
    guard @accordprobe.parse_json(contract.encode()) is Object(root) else {
      fail("fixture root")
    }
    root["interactions"] = Json([invalid_item])
    @fs.write_file(invalid[:], Json(root).stringify())
    let invalid_query = @shell.Cmd(moon, [
      "run",
      "--target",
      target,
      "cmd/probe",
      "--",
      invalid,
      origin,
      origin + "/state",
    ]).output()
    assert_eq(invalid_query.exit_code(), 2)
    assert_true(
      invalid_query.stderr().contains("/interactions/0/request/query/q/0"),
    )
    assert_eq(invalid_query.stdout(), "")
    assert_eq(setups, attempts)
    for changed in [false, true] {
      broken = changed
      let searched = @shell.Cmd(moon, [
        "run", "--target", target, "cmd/probe", "--", "examples/search.pact.json",
        origin,
      ]).output()
      assert_eq(searched.exit_code(), if changed { 1 } else { 0 })
      assert_eq(setups, attempts)
    }
    assert_eq(search_targets, [
      "/search?empty=&q=%E4%B8%AD%E6%96%87%20%2B&tag=a%26b&tag=second", "/search?empty=&q=%E4%B8%AD%E6%96%87%20%2B&tag=a%26b&tag=second",
    ])
    broken = false
    wrong_media_type = true
    let bad_media = @shell.Cmd(moon, [
      "run", "--target", target, "cmd/probe", "--", "examples/search.pact.json",
      origin,
    ]).output()
    assert_eq(bad_media.exit_code(), 1)
    assert_true(
      @json.parse(bad_media.stdout())
      is [
        {
          "errors": [],
          "mismatches": [{ "path": String("/headers/content-type"), .. }],
          ..
        },
      ],
    )
    for changed in [false, true] {
      broken = changed
      let readiness = @shell.Cmd(moon, [
        "run", "--target", target, "cmd/probe", "--", "examples/no-content.pact.json",
        origin,
      ]).output()
      assert_eq(readiness.exit_code(), if changed { 1 } else { 0 })
      guard @json.parse(readiness.stdout())
        is [{ "errors": [], "mismatches": Array(diffs), .. }] else {
        fail("readiness report: " + readiness.stdout() + readiness.stderr())
      }
      if changed {
        assert_true(diffs is [{ "path": String("/status"), .. }])
      } else {
        assert_true(diffs.is_empty())
      }
    }
    for changed in [false, true] {
      broken = changed
      let creation = @shell.Cmd(moon, [
        "run",
        "--target",
        target,
        "cmd/probe",
        "--",
        "examples/create-order.pact.json",
        origin,
        origin + "/state",
      ]).output()
      assert_eq(creation.exit_code(), if changed { 1 } else { 0 })
      guard @json.parse(creation.stdout())
        is [{ "errors": [], "mismatches": Array(diffs), .. }] else {
        fail("order creation report: " + creation.stdout() + creation.stderr())
      }
      if changed {
        assert_true(diffs is [{ "path": String("/body/created"), .. }])
      } else {
        assert_true(diffs.is_empty())
      }
      assert_true(!ready)
    }
    assert_eq(creations, 2)
    for changed in [false, true] {
      broken = changed
      let listed = @shell.Cmd(moon, [
        "run", "--target", target, "cmd/probe", "--", "examples/order-list.pact.json",
        origin,
      ]).output()
      assert_eq(listed.exit_code(), if changed { 1 } else { 0 })
      guard @json.parse(listed.stdout())
        is [{ "errors": [], "mismatches": Array(diffs), .. }] else {
        fail("list report: " + listed.stdout() + listed.stderr())
      }
      if changed {
        assert_true(diffs is [{ "path": String("/body/orders"), .. }])
      } else {
        assert_true(diffs.is_empty())
      }
    }
    broken = false
    let create = @accordprobe.compile(
      @fs.read_file("examples/create-order.pact.json").text(),
    )
    let readiness = @accordprobe.compile(
      @fs.read_file("examples/no-content.pact.json").text(),
    )
    let mixed = @accordprobe.parse_json(create.encode())
    guard mixed is Object(mixed_root) &&
      readiness.interaction(0) is Object(readiness_item) else {
      fail("selection fixture")
    }
    readiness_item["description"] = Json("check readiness only")
    let selection_before = (setups, creations, readiness_requests)
    // Even an unselected invalid interaction must fail before the first hook.
    guard create.interaction(0) is Object(bad_create) else {
      fail("create fixture")
    }
    bad_create["response"] = { "status": null }
    mixed_root["interactions"] = Json([Json(readiness_item), Json(bad_create)])
    @fs.write_file(invalid[:], mixed.stringify())
    let invalid_selection = @shell.Cmd(moon, [
      "run",
      "--target",
      target,
      "cmd/probe",
      "--",
      invalid,
      origin,
      origin + "/state",
      "--interaction",
      "check readiness only",
    ]).output()
    assert_eq(invalid_selection.exit_code(), 2)
    assert_true(
      invalid_selection.stderr().contains("/interactions/1/response/status"),
    )
    assert_eq(invalid_selection.stdout(), "")
    assert_eq((setups, creations, readiness_requests), selection_before)
    mixed_root["interactions"] = Json([
      create.interaction(0),
      Json(readiness_item),
    ])
    @fs.write_file(invalid[:], mixed.stringify())
    let unknown = @shell.Cmd(moon, [
      "run",
      "--target",
      target,
      "cmd/probe",
      "--",
      invalid,
      origin,
      origin + "/state",
      "--interaction",
      "check readiness only",
      "--interaction",
      "missing",
    ]).output()
    assert_eq(unknown.exit_code(), 2)
    assert_true(unknown.stderr().contains("unknown interaction description"))
    assert_eq((setups, creations, readiness_requests), selection_before)
    let readiness_before = readiness_requests
    let subset = @shell.Cmd(moon, [
      "run", "--target", target, "cmd/probe", "--", invalid, origin, "--interaction",
      "check readiness only",
    ]).output()
    assert_eq(subset.exit_code(), 0)
    assert_true(
      @json.parse(subset.stdout())
      is [
        {
          "description": String("check readiness only"),
          "errors": [],
          "mismatches": [],
          ..
        },
      ],
    )
    assert_eq(
      (setups, creations, readiness_requests),
      (selection_before.0, selection_before.1, readiness_before + 1),
    )
    broken = true
    let junit = @shell.Cmd(moon, [
      "run", "--target", target, "cmd/probe", "--", invalid, origin, "--format",
      "junit", "--interaction", "check readiness only",
    ]).output()
    assert_eq(junit.exit_code(), 1)
    assert_true(
      junit.stdout().has_prefix("<?xml version=\"1.0\" encoding=\"UTF-8\"?>"),
    )
    assert_true(
      junit.stdout().contains("tests=\"1\" failures=\"1\" errors=\"0\""),
    )
    assert_true(
      junit
      .stdout()
      .contains(
        "<failure message=\"contract mismatch\">/status: status differs",
      ),
    )
    assert_eq((setups, creations), (selection_before.0, selection_before.1))
    assert_eq(setups, cleanups)
    println(
      "HTTP/CLI integration passed: status-only responses, POST JSON, query encoding and state cleanup",
    )
  })
}
