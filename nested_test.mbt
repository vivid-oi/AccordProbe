///|
test "mixed children inherit field name and preserve binary and disposition" {
  let media = "multipart/form-data; boundary=x"
  let data = b"--x\r\nContent-Disposition: form-data; name=files\r\nContent-Type: multipart/mixed; boundary=y\r\n\r\n--y\r\nContent-Disposition: attachment; filename=a\r\n\r\n\xff\r\n--y--\r\n--x--"
  guard @accordprobe.form_data(media, data)
    is {
      "files": [
        {
          "value": {
            "files": [
              {
                "value": "/w==",
                "attributes": { "": "attachment", "filename": "a", .. },
                ..
              },
            ],
            ..
          },
          ..
        },
      ],
      ..
    } else {
    fail("missing file")
  }
}

///|
test "nested limits share one budget and reset after failure" {
  let part = "Content-Disposition: form-data; name=f\r\n"
  let mut body = "--0\r\n" + part + "\r\na\r\n--0--"
  for i in 1..<10 {
    body = "--\{i}\r\n" +
      part +
      "Content-Type: multipart/mixed; boundary=\{i-1}\r\n\r\n" +
      body +
      "\r\n--\{i}--"
    assert_eq(
      (Some(
        @accordprobe.form_data(
          "multipart/form-data; boundary=\{i}",
          @utf8.encode(body),
        ),
      ) catch {
        _ => None
      })
      is None,
      i >= 8,
    )
  }
  let mut parts = ""
  for i in 1..<=256 {
    parts += "--y\r\n" + part + "\r\na\r\n"
    if i >= 255 {
      let data = "--x\r\n" +
        part +
        "Content-Type: multipart/mixed; boundary=y\r\n\r\n" +
        parts +
        "--y--\r\n--x--"
      assert_eq(
        (Some(
          @accordprobe.form_data(
            "multipart/form-data; boundary=x",
            @utf8.encode(data),
          ),
        ) catch {
          _ => None
        })
        is None,
        i == 256,
      )
    }
  }
}
