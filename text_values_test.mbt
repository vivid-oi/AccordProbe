///|
fn rejected(
  kind : @accordprobe.Part,
  expected : Json,
  actual : Json,
) -> Array[String] raise {
  @accordprobe.match_part(kind, expected.stringify(), actual.stringify()).map(d => {
    d.path
  })
}

///|
let number_texts : Array[(String, Array[String], Array[String])] = [
  ("integer", ["40", "+4", "007"], ["4.0", "x", "", "-4"]),
  ("decimal", ["4.5", "-4", "1e3", ".5"], ["x", "", "4,5"]),
  ("number", ["4", "-4.5"], ["0x10", "four"]),
]

///|
test "number rules read header and query text" {
  for (kind, good, bad) in number_texts {
    let rule : Json = { "matchers": [{ "match": Json(kind) }] }
    let response : Json = {
      "headers": { "X-Total": "1" },
      "matchingRules": { "header": { "X-Total": rule } },
    }
    let request : Json = {
      "method": "GET",
      "path": "/",
      "query": { "page": ["1"] },
      "matchingRules": { "query": { "page": rule } },
    }
    let check = fn(text : String) raise {
      let header = rejected(ResponsePart, response, {
        "headers": { "x-total": Json(text) },
      })
      let query = rejected(Request, request, {
        "method": "GET",
        "path": "/",
        "query": { "page": [Json(text)] },
      })
      assert_eq(header.length(), query.length())
      header
    }
    for text in good {
      assert_eq(check(text), [])
    }
    for text in bad {
      assert_eq(check(text), ["/header/x-total"])
    }
  }
}

///|
test "number rules read XML attributes and text but not elements" {
  let expected = fn(path : String, kind : String) -> Json {
    let rules : Map[String, Json] = Map([
      (path, { "matchers": [{ "match": Json(kind) }] }),
    ])
    {
      "headers": { "Content-Type": "application/xml" },
      "body": "<shelf id='1'><price>9.50</price></shelf>",
      "matchingRules": { "body": Json(rules) },
    }
  }
  let actual = fn(id : String, price : String) -> Json {
    {
      "headers": { "Content-Type": "application/xml" },
      "body": Json("<shelf id='\{id}'><price>\{price}</price></shelf>"),
    }
  }
  for (kind, good, bad) in number_texts {
    let id = expected("$.shelf['@id']", kind)
    let price = expected("$.shelf.price.#text", kind)
    for text in good {
      assert_eq(rejected(ResponsePart, id, actual(text, "9.50")), [])
      assert_eq(rejected(ResponsePart, price, actual("1", text)), [])
    }
    for text in bad {
      assert_eq(rejected(ResponsePart, id, actual(text, "9.50")), [
        "/body/shelf/@id",
      ])
      assert_eq(rejected(ResponsePart, price, actual("1", text)), [
        "/body/shelf/price/0/#text",
      ])
    }
  }
  // The official verifier has no number rule for an element.
  assert_false(
    rejected(
      ResponsePart,
      expected("$.shelf.price", "number"),
      actual("1", "3"),
    ).is_empty(),
  )
}

///|
test "metadata numbers stay JSON values" {
  let expected : Json = {
    "metadata": { "partition": 3 },
    "contents": {},
    "matchingRules": {
      "metadata": { "partition": { "matchers": [{ "match": "integer" }] } },
    },
  }
  for (value, paths) in [(Json(4), []), (Json("4"), ["/metadata/partition"])] {
    assert_eq(
      rejected(Message, expected, {
        "metadata": { "partition": value },
        "contents": {},
      }),
      paths,
    )
  }
}

///|
test "message content types compare like the HTTP header" {
  for
    (example, received, same) in [
      ("application/json", "application/json; charset=utf-8", true),
      (
        "application/json;charset=UTF-8", "application/json; charset=utf-8", true,
      ),
      ("application/json; charset=utf-8", "application/json", false),
      ("application/json", "text/plain", false),
      ("application/json", "application/json; charset", false),
    ] {
    for key in ["contentType", "content-type"] {
      let part = fn(media : String) -> Json {
        let metadata : Map[String, Json] = Map([(key, Json(media))])
        { "metadata": Json(metadata), "contents": { "id": 1 } }
      }
      assert_eq(
        rejected(Message, part(example), part(received)),
        if same {
          []
        } else {
          ["/metadata/" + key]
        },
      )
    }
  }
  // Other metadata and an explicit equality rule remain exact.
  let topic : Json = { "metadata": { "topic": "a;b" }, "contents": 1 }
  assert_eq(
    rejected(Message, topic, { "metadata": { "topic": "a;b;c" }, "contents": 1 }),
    ["/metadata/topic"],
  )
  let exact : Json = {
    "metadata": { "contentType": "application/json" },
    "contents": 1,
    "matchingRules": {
      "metadata": { "contentType": { "matchers": [{ "match": "equality" }] } },
    },
  }
  assert_eq(
    rejected(Message, exact, {
      "metadata": { "contentType": "application/json; charset=utf-8" },
      "contents": 1,
    }),
    ["/metadata/contentType"],
  )
}
