///|
test "multipart preserves repeated fields and file bytes including false delimiter" {
  let media = "multipart/form-data; boundary=\"Ax\""
  let bytes = b"--Ax\r\nContent-Disposition: form-data; name=\"tag\"\r\n\r\ntea\r\n--Ax\r\nContent-Disposition: form-data; name=\"tag\"\r\n\r\nice\r\n--Ax\r\nContent-Disposition: form-data; name=\"a/b\"; filename=\"x;y\"\r\n\r\n\xff\r\n--AxZ\r\n--Ax--\r\n"
  guard @accordprobe.form_data(media, bytes)
    is {
      "tag": [{ "value": "tea", .. }, { "value": "ice", .. }],
      "a/b": [
        { "value": String(v), "attributes": { "filename": "x;y", .. }, .. },
      ],
      ..
    } else {
    fail("form")
  }
  assert_eq(v, "/w0KLS1BeFo=")
}

///|
test "multipart checks matching rules and rejects truncation without poisoning retries" {
  let body = "--x\r\nContent-Disposition: form-data; name=\"tag\"\r\n\r\ntea\r\n--x--"
  let h : Json = { "Content-Type": "multipart/form-data; boundary=x" }
  let example : Json = {
    "headers": h,
    "body": body,
    "matchingRules": {
      "body": {
        "$.tag[0].value": {
          "matchers": [{ "match": "regex", "regex": "^t.*" }],
        },
      },
    },
  }
  for value in ["tea", "iced", "toast"] {
    let actual : Json = {
      "headers": h,
      "body": body.replace_all(old="tea", new=value),
    }
    assert_eq(
      @accordprobe.match_part(
        ResponsePart,
        example.stringify(),
        actual.stringify(),
      ).is_empty(),
      value != "iced",
    )
  }
  for
    bad in [
      b"--x--", b"--x\r\n", b"--x\r\nX: y\r\n\r\nfoo\r\n--x--", b"--x\r\nContent-Disposition: form-data; name=a\r\n\r\nbroken",
    ] {
    assert_true(
      (Some(@accordprobe.form_data("multipart/form-data; boundary=x", bad)) catch {
        _ => None
      })
      is None,
    )
  }
}
