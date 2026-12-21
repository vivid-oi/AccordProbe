///|
test "raw binary differences include the first offset without payload disclosure" {
  assert_eq(@accordprobe.match_binary(b"", b""), [])
  assert_eq(
    @accordprobe.match_binary(b"\x00\xff", b"\x00\xfe")[0].reason,
    "binary content differs at byte 1",
  )
  assert_eq(
    @accordprobe.match_binary(b"a", b"ab")[0].reason,
    "expected 1 bytes, received 2",
  )
}

///|
test "signature recognition checks minimum length, not just supplied metadata" {
  for
    (mime, data) in [
      ("application/zstd", b"\x28\xb5\x2f\xfd"),
      ("application/x-xz", b"\xfd7zXZ\x00"),
      ("audio/flac", b"fLaC"),
      ("font/woff", b"wOFF"),
      ("font/woff2", b"wOF2"),
      ("image/png", b"\x89PNG\r\n\x1a\n"),
      ("image/jpeg", b"\xff\xd8\xff"),
      ("application/zip", b"PK\x03\x04"),
      ("application/pdf", b"%PDF-"),
      ("application/gzip", b"\x1f\x8b\x08"),
      ("image/gif", b"GIF89a"),
      ("audio/wav", b"RIFF1234WAVE"),
      ("image/webp", b"RIFF1234WEBP"),
      ("application/wasm", b"\x00asm\x01\x00\x00\x00"),
    ] {
    assert_eq(@accordprobe.match_binary(b"", data, content_type=mime), [])
    assert_false(
      @accordprobe.match_binary(b"", b"\xff", content_type=mime).is_empty(),
    )
  }
  assert_true(
    (Some(@accordprobe.match_binary(b"", b"", content_type="image/unknown")) catch {
      _ => None
    })
    is None,
  )
}

///|
test "message binary contents strictly reject malformed alphabet and padding" {
  let j =
    #|{"metaData":{"contentType":"application/octet-stream"},"contents":"/w=="}
  for bad in ["_w==", "/x==", "/w", "/w  ", "/w==/w=="] {
    try
      ignore(
        @accordprobe.match_part(Message, j, j.replace_all(old="/w==", new=bad)),
      )
    catch {
      @accordprobe.Invalid(reason) =>
        assert_true(reason.contains("/actual/contents"))
    } noraise {
      _ => fail(bad)
    }
  }
  assert_eq(@accordprobe.match_part(Message, j, j), [])
  assert_eq(
    @accordprobe.match_part(Message, j, j.replace_all(old="/w==", new="AA=="))[0].path,
    "/contents",
  )
}

///|
test "binary group checks the data independently of MIME declaration" {
  let expected =
    #|{"headers":{"Content-Type":"image/png"},"body":"iVBORw0KGgo=","matchingRules":{"body":{"$":{"combine":"OR","matchers":[{"match":"equality"},{"match":"contentType","value":"image/png"}]}}}}
  let actual =
    #|{"headers":{"Content-Type":"image/png"},"body":"iVBORw0KGgoA"}
  assert_eq(@accordprobe.match_part(ResponsePart, expected, actual), [])
  assert_eq(
    @accordprobe.match_part(
      ResponsePart,
      expected,
      actual.replace_all(old="iVBORw0KGgoA", new="AAAA"),
    )[0].path,
    "/body",
  )
  assert_eq(
    @accordprobe.match_part(
      ResponsePart,
      expected.replace_all(old="\"OR\"", new="\"AND\""),
      actual,
    )[0].path,
    "/body",
  )
}

///|
test "opaque protocol payloads retain exact bytes" {
  for
    media in [
      "application/cbor", "application/protobuf", "application/x-protobuf",
    ] {
    let req : Json = {
      "method": "POST",
      "path": "/",
      "headers": { "Content-Type": media },
      "body": "/w==",
    }
    let res : Json = {
      "status": 200,
      "headers": { "Content-Type": media },
      "body": "/w==",
    }
    let p = @accordprobe.prepare_exchange(req.stringify(), res.stringify())
    assert_eq(p.payload, Some(b"\xff"))
    assert_eq(p.check(200, { "Content-Type": media }, b"\xff"), [])
    assert_false(p.check(200, { "Content-Type": media }, b"\xfe").is_empty())
  }
}
