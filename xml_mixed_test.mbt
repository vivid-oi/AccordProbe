///|
test "XML direct text and child attributes use separate matcher paths" {
  let expected : Json = {
    "headers": { "Content-Type": "application/xml" },
    "body": "<p>Hi <b id='1'>tea</b> !</p>",
    "matchingRules": {
      "body": {
        "$.p['#text']": {
          "combine": "OR",
          "matchers": [
            { "match": "regex", "regex": "^Hi!$" },
            { "match": "regex", "regex": "^Hey!$" },
          ],
        },
        "$.p.b['@id']": {
          "combine": "OR",
          "matchers": [
            { "match": "equality" },
            { "match": "regex", "regex": "^x$" },
          ],
        },
      },
    },
  }
  for
    (body, paths) in [
      ("<p> Hey <b id='x'>tea</b> !</p>", []),
      ("<p>Bye<b id='1'>tea</b>!</p>", ["/body/p/#text"]),
      ("<p>Hi<b id='2'>tea</b>!</p>", ["/body/p/b/0/@id"]),
      ("<p>Hi<b id='1'>coffee</b>!</p>", ["/body/p/b/0/#text"]),
    ] {
    let actual : Json = {
      "headers": { "Content-Type": "application/xml" },
      "body": body,
    }
    assert_eq(
      @accordprobe.match_part(
        ResponsePart,
        expected.stringify(),
        actual.stringify(),
      ).map(d => d.path),
      paths,
    )
  }
}
