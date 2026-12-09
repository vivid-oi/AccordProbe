///|
fn compare_typed_scalar(
  expected : Json,
  actual : Json,
  path : String,
  out : Array[Mismatch],
) -> Unit {
  let same = match (expected, actual) {
    (String(_), String(_))
    | (True | False, True | False)
    | (Number(_), Number(_)) => true
    _ => false
  }
  if !same {
    out.push({ path, reason: "type differs", })
  }
}

///|
fn compare_typed_array(
  expected : Json,
  actual : Json,
  path : String,
  min : Int32,
  max : Int32?,
  out : Array[Mismatch],
) -> Unit raise ContractError {
  guard expected is [item] else { abort("compiled array template") }
  guard actual is Array(items) else {
    out.push({ path, reason: "expected an array", })
    return
  }
  if items.length() < min {
    out.push({ path, reason: "array length below minimum " + min.to_string(), })
  }
  if max is Some(max) && items.length() > max {
    out.push({
      path,
      reason: "array length exceeds maximum " + max.to_string(),
    })
  }
  match item {
    Object(fields) => {
      if items.length() > 100000 / fields.length() {
        raise Invalid(path + ": typed array exceeds 100000 field comparisons")
      }
      let keys = fields.keys().collect()
      keys.sort_by((a, b) => a.lexical_compare(b))
      for i, value in items {
        let item_path = path + "/" + i.to_string()
        guard value is Object(record) else {
          out.push({ path: item_path, reason: "expected an object", })
          continue
        }
        for key in keys {
          let field_path = item_path + "/" + pointer(key)
          match record.get(key) {
            Some(actual_field) =>
              compare_typed_scalar(fields[key], actual_field, field_path, out)
            None =>
              out.push({
                path: field_path,
                reason: "required example field missing",
              })
          }
        }
      }
    }
    _ => {
      if items.length() > 100000 {
        raise Invalid(path + ": typed array exceeds 100000 item comparisons")
      }
      for i, value in items {
        compare_typed_scalar(item, value, path + "/" + i.to_string(), out)
      }
    }
  }
}
