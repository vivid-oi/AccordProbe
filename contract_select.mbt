///|
/// Select exact interaction descriptions while retaining the original order.
/// A description shared by several provider states selects all of them.
/// Empty, duplicated and unknown selections are rejected before execution.
pub fn Contract::select(
  self : Contract,
  descriptions : ArrayView[String],
) -> Contract raise ContractError {
  if descriptions.is_empty() || descriptions.length() > self.count() {
    raise Invalid(
      "select between 1 and " +
      self.count().to_string() +
      " interaction descriptions",
    )
  }
  let wanted : Map[String, Bool] = Map([])
  for name in descriptions {
    if wanted.contains(name) {
      raise Invalid("duplicate interaction selection: " + name)
    }
    wanted[name] = false
  }
  guard self.source is Object(root) && root["interactions"] is Array(items) else {
    abort("compiled contract")
  }
  let selected : Array[Json] = []
  let matchers = []
  let requests = []
  let response_media = []
  for index, item in items {
    guard item is { "description": String(name), .. } else {
      abort("compiled interaction")
    }
    if wanted.contains(name) {
      wanted[name] = true
      selected.push(item)
      matchers.push(self.matchers[index])
      requests.push(self.requests[index])
      response_media.push(self.response_media[index])
    }
  }
  for name in descriptions {
    if !wanted[name] {
      raise Invalid("unknown interaction description: " + name)
    }
  }
  // Compiled data is internal and read-only. Only the root and index arrays
  // change, so selecting does not reserialize or recompile the contract.
  let source : Map[String, Json] = Map([])
  for key, value in root {
    source[key] = if key == "interactions" { Json(selected) } else { value }
  }
  { source: Json(source), matchers, requests, response_media, }
}
