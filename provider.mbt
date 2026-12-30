///|
pub struct Verification {
  priv suite : String
  priv cases : Array[Json]
  code : Int32
}

///|
pub fn Verification::junit(self : Verification) -> String {
  render_suite(self.suite, self.cases)
}

///|
pub fn Verification::report(self : Verification) -> Json {
  detached_json({
    "suite": self.suite,
    "exit_code": self.code,
    "interactions": Json(self.cases),
  })
}

///|
fn suite_name(root : Map[String, Json]) -> String raise ContractError {
  guard req(root, "metadata", "")
    is { "pactSpecification": { "version": "3.0.0", .. }, .. } else {
    raise Invalid("/metadata/pactSpecification/version: expected 3.0.0")
  }
  let names = []
  for k in ["consumer", "provider"] {
    let party = object(req(root, k, ""), ["name"], "/" + k)
    let name = required_string(party, "name", "/" + k)
    guard !name.is_empty() else { raise Invalid("/" + k + "/name: empty") }
    names.push(name)
  }
  names.join(" -> ")
}

///|
/// Pact identifies an interaction by its description together with its provider
/// states, so one description may cover several states.
fn case_name(
  fields : Map[String, Json],
  seen : Map[String, Bool],
  base : String,
) -> String raise ContractError {
  let name = required_string(fields, "description", base)
  guard !name.is_empty() else {
    raise Invalid(base + "/description: expected nonempty text")
  }
  let states = fields.get("providerStates").unwrap_or([])
  let key = Json([Json(name), states]).stringify()
  guard !seen.contains(key) else {
    raise Invalid(base + "/description: repeated with the same provider states")
  }
  seen[key] = true
  name
}

///|
/// Reports name the states only. Parameters may hold provider data.
fn state_names(states : Array[Json]) -> Json {
  Json(states.map(state => state_info(state).0))
}

///|
fn provider_states(
  m : Map[String, Json],
  base : String,
) -> Array[Json] raise ContractError {
  guard m.get("providerStates").unwrap_or([]) is Array(states) &&
    states.length() <= 16 else {
    raise Invalid(base + "/providerStates: expected up to 16 states")
  }
  for i, state in states {
    let p = base + "/providerStates/\{i}"
    let info = object(state, ["name", "params"], p)
    drop_null(info, ["params"])
    guard !required_string(info, "name", p).is_empty() else {
      raise Invalid(p + "/name: empty")
    }
    ignore(fields_of(info, "params", p))
  }
  states
}

///|
fn merge_context(
  context : Map[String, Json],
  raw : String,
  at : String,
) -> Unit raise ContractError {
  if raw.is_empty() {
    return
  }
  guard parse_json(raw) is Object(values) else {
    raise Invalid(at + ": expected JSON object")
  }
  for k, v in values {
    if context.get(k) is Some(previous) && previous.stringify() != v.stringify() {
      raise Invalid(at + "/" + pointer(k) + ": conflicting provider values")
    }
    context[k] = v
  }
  ignore(parse_json(Json(context).stringify()))
}

///|
/// Generators read what the state hook returned, then the parameters recorded
/// in the contract. A later state overrides an earlier one.
fn with_state_params(
  states : Array[Json],
  returned : Map[String, Json],
) -> Map[String, Json] {
  let values : Map[String, Json] = Map([])
  for state in states {
    if state_info(state).1 is Object(params) {
      for k, v in params {
        values[k] = v
      }
    }
  }
  for k, v in returned {
    values[k] = v
  }
  values
}

///|
/// Validate the batch before calling hooks. Setup returns an object or empty text.
/// Cleanup receives the original parameters, including for partially failed setup.
pub async fn verify_provider(
  source : String,
  send : async (Exchange) -> Array[Mismatch],
  hook? : async (String, Json, Bool) -> String,
  seed~ : Bytes = b"12345678901234567890123456789012",
  now~ : String = "",
) -> Verification raise ContractError {
  let root = stored_object(
    parse_json(source),
    ["consumer", "provider", "metadata", "interactions"],
    "",
  )
  let suite = suite_name(root)
  let stream = Generation::new(Provider, seed, now~)
  guard root.get("interactions") is Some(Array(items)) &&
    !items.is_empty() &&
    items.length() <= 256 else {
    raise Invalid("/interactions: expected 1..256 interactions")
  }
  let plans = []
  let seen = Map([])
  for i, item in items {
    let base = "/interactions/\{i}"
    let m = stored_object(
      item,
      ["description", "providerStates", "request", "response"],
      base,
    )
    drop_null(m, ["providerStates"])
    let name = case_name(m, seen, base)
    let states = provider_states(m, base)
    if !states.is_empty() && hook is None {
      raise Invalid(base + "/providerStates: hook required")
    }
    let request = req(m, "request", base)
    let response = req(m, "response", base).stringify()
    guard request is Object(r) else {
      raise Invalid(base + "/request: expected object")
    }
    let literal = r.copy()
    literal.remove("generators")
    ignore(prepare_exchange(Json(literal).stringify(), response)) catch {
      Invalid(reason) => raise Invalid(base + reason)
    }
    plans.push((base, name, states, request.stringify(), response))
  }
  let cases : Array[Json] = []
  let mut code = 0
  let mut stop = false
  for (base, name, states, req_text, res_text) in plans {
    let errors = []
    let mut diffs : Array[Mismatch] = []
    let mut attempted = 0
    let context = Map([])
    if stop {
      errors.push("skipped after cleanup failure")
    } else {
      try {
        if hook is Some(call) {
          for j, state in states {
            let (key, params) = state_info(state)
            attempted += 1
            let raw = call(key, params, true)
            merge_context(context, raw, base + "/providerStates/\{j}")
          }
        }
        let current : Generation = {
          ..stream,
          state: with_state_params(states, context),
        }
        let request = current.generate(Request, req_text)
        diffs = send(prepare_exchange(request, res_text))
      } catch {
        Invalid(reason) => errors.push(base + ": " + reason)
        _ => errors.push(base + ": setup or transport failed")
      }
      if hook is Some(call) {
        while attempted > 0 {
          attempted -= 1
          let (key, params) = state_info(states[attempted])
          ignore(call(key, params, false)) catch {
            _ => {
              stop = true
              errors.push(base + "/providerStates/\{attempted}: cleanup failed")
            }
          }
        }
      }
    }
    if !errors.is_empty() {
      code = 2
    } else if !diffs.is_empty() && code == 0 {
      code = 1
    }
    cases.push({
      "description": name,
      "provider_states": state_names(states),
      "mismatches": Json(diffs),
      "errors": Json(errors),
    })
  }
  { suite, cases, code, }
}
