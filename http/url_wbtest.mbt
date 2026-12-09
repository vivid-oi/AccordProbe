///|
test "URL preflight splits origin and hook path without changing host" {
  assert_eq(url_parts("http://127.0.0.1:8080"), ("http://127.0.0.1:8080", "/"))
  assert_eq(
    url_parts("https://example.com/hooks/state"),
    ("https://example.com", "/hooks/state"),
  )
  assert_eq(url_parts("http://[::1]:8080/"), ("http://[::1]:8080", "/"))
  for
    bad in [
      "file:///secret", "http:///x", "http://x@y/", "http://host/?x", "http://host/#x",
      "http://host\\evil", "http://host\n/x", "http://%68ost/",
    ] {
    assert_true((Some(url_parts(bad)) catch { _ => None }) is None)
  }
}
