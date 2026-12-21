///|
/// Verify Pact message-provider responses. State descriptors travel with the POST.
pub async fn verify_delivery(
  source : String,
  fetch : async (Json) -> (String, String, Bytes),
  now~ : String = "",
) -> Verification raise ContractError {
  let root = object(
    parse_json(source),
    ["consumer", "provider", "metadata", "messages"],
    "",
  )
  let suite = suite_name(root)
  guard root.get("messages") is Some(Array(items)) &&
    !items.is_empty() &&
    items.length() <= 256 else {
    raise Invalid("/messages: expected 1..256 messages")
  }
  let plans = []
  let seen = Map([])
  let stream = Generation::new(
    Provider,
    b"12345678901234567890123456789012",
    now~,
  )
  for i, item in items {
    let base = "/messages/\{i}"
    let m = object(
      item,
      [
        "description", "contents", "metadata", "metaData", "generators", "providerStates",
        "matchingRules",
      ],
      base,
    )
    let name = required_string(m, "description", base)
    guard !name.is_empty() && !seen.contains(name) else {
      raise Invalid(base + "/description: expected unique description")
    }
    seen[name] = true
    let states = provider_states(m, base)
    let context = Map([])
    for state in states {
      let (_, params) = state_info(state)
      merge_context(context, params.stringify(), base + "/providerStates")
    }
    let g : Generation = { ..stream, state: context, }
    let body = m.copy()
    body.remove("description")
    body.remove("providerStates")
    let expected = parse_json(g.generate(Message, Json(body).stringify()))
    ignore(compare_parts(Message, expected, Json::empty_object())) catch {
      Invalid(reason) => raise Invalid(base + reason)
    }
    let post : Json = { "description": name, "providerStates": Json(states) }
    plans.push((base, name, expected, post))
  }
  let cases : Array[Json] = []
  let mut code = 0
  for (base, name, expected, post) in plans {
    let errors = []
    let mut diffs : Array[Mismatch] = []
    try {
      let (media, encoded, data) = fetch(post)
      let metadata : Map[String, Json] = if encoded.is_empty() {
        Map([])
      } else {
        let decoded = decode_binary(Json(encoded), base + "/metadata")
        let text = @utf8.decode(decoded) catch {
          _ => raise Invalid("/metadata: invalid UTF-8")
        }
        guard parse_json(text) is Object(obj) else {
          raise Invalid("/metadata: expected object")
        }
        obj
      }
      if !media.is_empty() && !metadata.contains("contentType") {
        metadata["contentType"] = Json(media)
      }
      let content_type = match metadata.get("contentType") {
        Some(String(t)) => t
        None => media
        _ => raise Invalid("/metadata/contentType: expected string")
      }
      let payload = decode_payload(data, content_type, "/contents")
      let actual : Json = { "contents": payload, "metadata": Json(metadata) }
      diffs = compare_parts(Message, expected, actual).map(d => Mismatch::{
        path: base + d.path,
        reason: d.reason,
      })
    } catch {
      Invalid(reason) => errors.push(base + ": " + reason)
      _ => errors.push(base + ": message delivery failed")
    }
    if !errors.is_empty() {
      code = 2
    } else if !diffs.is_empty() && code == 0 {
      code = 1
    }
    cases.push({
      "description": name,
      "mismatches": Json(diffs),
      "errors": Json(errors),
    })
  }
  { suite, cases, code, }
}
