///|
pub(all) enum MessageAction {
  Prepare(String, Json)
  Produce(String)
  Release(String, Json)
}

///|
/// Produce returns a JSON envelope with contents and metadata.
pub async fn verify_messages(
  source : String,
  handler : async (MessageAction) -> String,
  generation? : Generation,
) -> Array[Mismatch] raise ContractError {
  let root = stored_object(
    parse_json(source),
    ["consumer", "provider", "metadata", "messages"],
    "",
  )
  for k in ["consumer", "provider"] {
    let party = object(req(root, k, ""), ["name"], "/" + k)
    guard !required_string(party, "name", "/" + k).is_empty() else {
      raise Invalid("/" + k + "/name: empty")
    }
  }
  guard root.get("metadata")
    is Some({ "pactSpecification": { "version": "3.0.0", .. }, .. }) else {
    raise Invalid("/metadata: expected V3")
  }
  guard root.get("messages") is Some(Array(items)) &&
    !items.is_empty() &&
    items.length() <= 256 else {
    raise Invalid("/messages: expected 1..256 messages")
  }
  let plans = []
  for i, item in items {
    let base = "/messages/\{i}"
    let m = stored_object(
      item,
      [
        "description", "providerStates", "contents", "metadata", "metaData", "matchingRules",
        "generators",
      ],
      base,
    )
    let name = required_string(m, "description", base)
    guard !name.is_empty() else { raise Invalid(base + "/description: empty") }
    guard m.get("providerStates").unwrap_or([]) is Array(states) &&
      states.length() <= 16 else {
      raise Invalid(base + "/providerStates: expected up to 16 states")
    }
    for j, v in states {
      let p = base + "/providerStates/\{j}"
      let state = object(v, ["name", "params"], p)
      guard !required_string(state, "name", p).is_empty() else {
        raise Invalid(p + "/name: empty")
      }
      ignore(fields_of(state, "params", p))
    }
    m.remove("description")
    m.remove("providerStates")
    let expected = if m.contains("generators") {
      guard generation is Some(g) else {
        raise Invalid(base + "/generators: supply a generation stream")
      }
      let current : Generation = {
        ..g,
        state: with_state_params(states, g.state),
      }
      parse_json(current.generate(Message, Json(m).stringify()))
    } else {
      Json(m)
    }
    ignore(compare_parts(Message, expected, Json::empty_object())) catch {
      Invalid(reason) => raise Invalid(base + reason)
    }
    plans.push((base, name, states, expected))
  }
  let out = []
  for (base, name, states, expected) in plans {
    let mut attempted = 0
    let errors = []
    try {
      for state in states {
        let (n, p) = state_info(state)
        attempted += 1
        ignore(handler(Prepare(n, p)))
      }
      let actual = handler(Produce(name))
      for d in compare_parts(Message, expected, parse_json(actual)) {
        out.push({ path: base + d.path, reason: d.reason, })
      }
    } catch {
      e => errors.push(base + ": " + e.to_string())
    }
    while attempted > 0 {
      attempted -= 1
      let (n, p) = state_info(states[attempted])
      ignore(handler(Release(n, p))) catch {
        e =>
          errors.push(
            base + "/providerStates/\{attempted}/cleanup: " + e.to_string(),
          )
      }
    }
    if !errors.is_empty() {
      raise Invalid(errors.join("\n"))
    }
  }
  out
}
