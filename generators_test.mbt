///|
fn stream() -> @accordprobe.Generation raise {
  @accordprobe.Generation::new(
    Provider,
    b"12345678901234567890123456789012",
    now="2024-02-29T10:20:30.123Z",
    context="{\"id\":42}",
  )
}

///|
test "generated examples preserve other fields and replay exactly" {
  let src =
    #|{"method":"POST","path":"/x","query":{"a":["1"]},"headers":{"x":"old"},"body":{"save":7,"ref":"","id":0,"price":0,"date":"","time":"","ts":"","flag":true,"uuid":""},"generators":{"path":{"type":"ProviderState","expression":"/orders/\u0024{id}"},"query":{"a":{"type":"RandomInt","min":2,"max":2}},"header":{"x":{"type":"RandomHexadecimal","digits":4}},"body":{"$.ref":{"type":"Regex","regex":"^ORD-\\d{3}$"},"$.id":{"type":"ProviderState","expression":"id","dataType":"INTEGER"},"$.price":{"type":"RandomDecimal","digits":4},"$.date":{"type":"Date"},"$.time":{"type":"Time"},"$.ts":{"type":"DateTime","format":"yyyy/MM/dd - HH:mm:ss.S"},"$.flag":{"type":"RandomBoolean"},"$.uuid":{"type":"Uuid"}}}}
  let result = stream().generate(Request, src)
  assert_eq(result, stream().generate(Request, src))
  guard @accordprobe.parse_json(result)
    is {
      "path": "/orders/42",
      "query": { "a": ["2"], .. },
      "headers": { "x": String(x), .. },
      "body": {
        "save": 7,
        "id": 42,
        "date": "2024-02-29",
        "time": "10:20:30",
        "ts": "2024/02/29 - 10:20:30.1",
        "uuid": String(uuid),
        "ref": String(code),
        ..
      },
      ..
    } else {
    fail(result)
  }
  assert_eq(uuid.length(), 32)
  assert_eq(x.length(), 4)
  assert_true(re"^ORD-[0-9]{3}$".execute(code) is Some(_))
}

///|
test "generator failures have paths and allow recovery" {
  let g = stream()
  let src =
    #|{"status":200,"body":"x","generators":{"status":{"type":"RandomInt","min":201,"max":201},"body":{"$":{"type":"RandomString","size":5}}}}
  try
    ignore(g.generate(ResponsePart, src.replace_all(old=":5", new=":0")))
  catch {
    @accordprobe.Invalid(s) =>
      assert_true(s.contains("/generators/body/$/size"))
  } noraise {
    _ => fail("invalid size")
  }
  assert_true(
    @accordprobe.parse_json(g.generate(ResponsePart, src))
    is { "status": 201, "body": String(_), .. },
  )
}

///|
test "materialized provider request reaches the same session transport boundary" {
  let g = stream()
  let src =
    #|{"method":"GET","path":"/items/7","generators":{"path":{"type":"ProviderState","expression":"/items/\u0024{id}"}}}
  let request = g.generate(Request, src)
  let contract = @accordprobe.compile(
    fixture().replace_all(
      old="{\"method\":\"GET\",\"path\":\"/items/7\"}",
      new=request,
    ),
  )
  assert_true(@accordprobe.Session::new(contract).action() is Send("/items/42"))
  let consumer = @accordprobe.Generation::new(
    Consumer,
    b"12345678901234567890123456789012",
    context="{\"mockServer\":{\"url\":\"http://localhost:8080\"}}",
  )
  assert_true(consumer.generate(Request, src).contains("/items/7"))
  let link =
    #|{"body":"http://example/item","generators":{"body":{"$":{"type":"MockServerURL","example":"http://example/item","regex":"http://example(/.*)"}}}}
  assert_true(
    consumer.generate(ResponsePart, link).contains("http://localhost:8080/item"),
  )
  assert_true(g.generate(ResponsePart, link).contains("http://example/item"))
}
