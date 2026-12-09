///|
/// Summarize the compiled plan without exporting bodies, query values or state
/// parameters. Interaction order matches verification order.
pub fn Contract::summary(self : Contract) -> Json {
  guard self.source
    is {
      "consumer": { "name": String(consumer), .. },
      "provider": { "name": String(provider), .. },
      "interactions": Array(items),
      ..
    } else {
    abort("compiled contract")
  }
  let interactions : Array[Json] = []
  for item in items {
    guard item is Object(fields) &&
      fields["request"]
      is { "method": String(http_method), "path": String(path), .. } &&
      fields["response"] is Object(response) else {
      abort("compiled interaction")
    }
    let states : Array[String] = []
    if fields.get("providerStates") is Some(Array(values)) {
      for state in values {
        guard state is { "name": String(name), .. } else {
          abort("compiled provider state")
        }
        states.push(name)
      }
    }
    interactions.push({
      "description": fields["description"],
      "method": http_method,
      "path": path,
      "expected_status": response["status"],
      "asserts_body": response.contains("body"),
      "provider_states": Json(states),
    })
  }
  {
    "consumer": consumer,
    "provider": provider,
    "interactions": Json(interactions),
  }
}
