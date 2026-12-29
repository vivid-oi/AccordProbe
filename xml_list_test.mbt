///|
fn shelf(body : String, path? : String) -> String {
  let part : Map[String, Json] = Map([
    ("headers", { "Content-Type": "application/xml" }),
    ("body", Json(body)),
  ])
  if path is Some(p) {
    let rules : Map[String, Json] = Map([
      (p, { "matchers": [{ "match": "type" }] }),
    ])
    part["matchingRules"] = { "body": Json(rules) }
  }
  Json(part).stringify()
}

///|
test "a type rule repeats XML elements and checks every item" {
  let book = fn(title : String) {
    "<book><title>\{title}</title><year>1</year></book>"
  }
  let example = "<shelf>" + book("a") + book("b") + "</shelf>"
  let whole = "<book><title>z</title></book>"
  for path in ["$.shelf", "$.shelf.book"] {
    let check = fn(items : Array[String]) raise {
      @accordprobe.match_part(
        ResponsePart,
        shelf(example, path~),
        shelf("<shelf>" + items.join("") + "</shelf>"),
      ).map(d => d.path)
    }
    assert_eq(check([book("x")]), [])
    assert_eq(check([book("x"), book("y"), book("z")]), [])
    assert_eq(check([]), ["/body/shelf/book"])
    assert_eq(check([whole]), ["/body/shelf/book/0/year"])
    assert_eq(check([book("x"), book("y"), whole]), ["/body/shelf/book/2/year"])
  }
  // Without a rule the example fixes the smallest number of items.
  let fixed = @accordprobe.match_part(
    ResponsePart,
    shelf(example),
    shelf("<shelf>" + book("a") + "</shelf>"),
  )
  assert_eq(fixed.map(d => d.path), ["/body/shelf/book"])
}
