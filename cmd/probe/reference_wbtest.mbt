///|
test "a missing, duplicated or inconsistent verifier row cannot authorize a pass" {
  let a : Json = { "description": "one", "result": "OK" }
  let b : Json = { "description": "two", "result": "OK" }
  let c : Json = { "description": "two", "result": "Error" }
  let mismatch : Json = { "mismatch": { "type": "mismatches" } }
  let execution : Json = { "mismatch": { "type": "error" } }
  for
    (rows, errors, ok, exit, valid) in [
      ([a, b], [], true, 0, true),
      ([a], [], true, 0, false),
      ([a, a], [], true, 0, false),
      ([a, c], [], true, 0, false),
      ([a, c], [execution], false, 1, false),
      ([a, c], [mismatch], false, 0, false),
      ([a, c], [mismatch], false, 1, true),
      ([b, a], [], true, 0, true),
    ] {
    let report : Json = {
      "interactionResults": Json(rows),
      "errors": Json(errors),
      "result": ok,
    }
    assert_eq(
      (Some(verify_rows(["one", "two"], report, exit)) catch { _ => None })
      is Some(_),
      valid,
    )
  }
}
