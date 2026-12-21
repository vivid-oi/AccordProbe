///|
fn corpus_rules() -> Array[Group] {
  let groups : Array[Group] = []
  for i in 0..<63 {
    for
      steps in [
        [Field("f" + i.to_string()), AnyIndex, Field("id")],
        [AnyField, Index(i), Field("id")],
        [Field("f" + i.to_string()), Index(i)],
        [Field("f" + i.to_string())],
      ] {
      groups.push({ steps, any: false, rules: [Equal], })
    }
  }
  groups
}

///|
test "compiled paths agree with independent linear scan on ties, prefixes and misses" {
  let groups = corpus_rules()
  let index = rule_index(groups)
  for i in 0..<65 {
    for j in 0..<65 {
      for key in ["id", "other"] {
        let steps = [Field("f" + i.to_string()), Index(j), Field(key)]
        assert_true(
          index.select(steps).map(g => g.steps) ==
          best_group(groups, steps).map(g => g.steps),
        )
      }
    }
  }
}

///|
test "bench indexed and linear lookup on 252 rules" (b : @bench.T) {
  let groups = corpus_rules()
  let index = rule_index(groups)
  let path = [Field("f59"), Index(42), Field("id")]
  b.bench(name="indexed", () => b.keep(index.select(path)))
  b.bench(name="linear", () => b.keep(best_group(groups, path)))
}
