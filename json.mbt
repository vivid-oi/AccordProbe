///|
// Copy internal values without applying the untrusted input limits to reports
// or reserializing already validated contract data.
fn detached_json(value : Json) -> Json {
  match value {
    Array(items) => Json(items.map(detached_json))
    Object(fields) => {
      let copy : Map[String, Json] = Map([])
      for key, child in fields {
        copy[key] = detached_json(child)
      }
      Json(copy)
    }
    _ => value
  }
}

///|
pub fn parse_json(source : String) -> Json raise ContractError {
  if source.length() > 1000000 {
    raise Invalid("JSON exceeds 1M code units")
  }
  let value = @json.parse(
    source[:],
    max_nesting_depth=32,
    reject_duplicate_keys=true,
    preserve_number_repr=true,
  ) catch {
    e => raise Invalid(e.to_string())
  }
  check_numbers(value)
  value
}
