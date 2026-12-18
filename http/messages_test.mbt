///|
async test "generated metadata and contents, cleanup on failure, retry with mismatches" {
  let src =
    #|{"consumer":{"name":"c"},"provider":{"name":"p"},"metadata":{"pactSpecification":{"version":"3.0.0"}},"messages":[{"description":"evt","providerStates":[{"name":"one"},{"name":"two"}],"contents":{"id":0},"metadata":{"topic":"old"},"generators":{"body":{"$.id":{"type":"ProviderState","expression":"id"}},"metadata":{"topic":{"type":"ProviderState","expression":"id"}}}}]}
  for bad in [true, false] {
    let released = []
    let result = Some(
      @accordprobe.verify_messages(
        src,
        a => {
          match a {
            Prepare(_, _) => ""
            Produce(_) if bad => fail("offline")
            Produce(_) =>
              (
                #|{"contents":{"id":9},"metadata":{"topic":"old"}}
              )
            Release(k, _) => {
              released.push(k)
              ""
            }
          }
        },
        generation=@accordprobe.Generation::new(
          Provider,
          b"12345678901234567890123456789012",
          context="{\"id\":42}",
        ),
      ),
    ) catch {
      _ => None
    }
    assert_eq(released, ["two", "one"])
    if bad {
      assert_true(result is None)
    } else {
      assert_eq(result.unwrap().map(d => d.path), [
        "/messages/0/metadata/topic", "/messages/0/contents/id",
      ])
    }
  }
}
