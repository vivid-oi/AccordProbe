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
