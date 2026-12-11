///|
priv struct ExactNumber {
  negative : Bool
  digits : String
  power : Int32
  decimal : Bool
}

///|
// The JSON parser validates the grammar first. Work from the retained token
// instead of the approximate Double stored alongside it.
fn exact_number(token : String) -> ExactNumber raise ContractError {
  if token.length() > 128 {
    raise Invalid("JSON number exceeds 128 characters")
  }
  let mut i = if token.has_prefix("-") { 1 } else { 0 }
  let digits = StringBuilder()
  let mut fractional = 0
  let mut point = false
  while i < token.length() &&
        token.code_unit_at(i) != 'e' &&
        token.code_unit_at(i) != 'E' {
    let c = token.code_unit_at(i).to_int().unsafe_to_char()
    if c == '.' {
      point = true
    } else {
      digits.write_char(c)
      if point {
        fractional += 1
      }
    }
    i += 1
  }
  let has_exponent = i < token.length()
  let mut exponent = 0
  if has_exponent {
    i += 1
    let negative = token.code_unit_at(i) == '-'
    if negative || token.code_unit_at(i) == '+' {
      i += 1
    }
    while i < token.length() {
      exponent = exponent * 10 + token.code_unit_at(i).to_int() - 48
      if exponent > 128 {
        raise Invalid("JSON number exponent exceeds 128")
      }
      i += 1
    }
    if negative {
      exponent = -exponent
    }
  }
  let decimal = point || has_exponent
  let coefficient = digits.to_string()
  if !decimal && (coefficient.length() > 15 || token == "-0") {
    raise Invalid(
      "plain integer must have at most 15 digits and cannot be negative zero",
    )
  }
  let mut start = 0
  while start < coefficient.length() && coefficient.code_unit_at(start) == '0' {
    start += 1
  }
  if start == coefficient.length() {
    return { negative: false, digits: "0", power: 0, decimal, }
  }
  let mut end = coefficient.length()
  while coefficient.code_unit_at(end - 1) == '0' {
    end -= 1
  }
  {
    negative: token.has_prefix("-"),
    digits: coefficient[start:end].to_owned(),
    power: exponent - fractional + coefficient.length() - end,
    decimal,
  }
}

///|
fn is_decimal(value : Json) -> Bool {
  guard value is Number(_, repr=Some(token)) else { return false }
  token.contains(".") || token.contains("e") || token.contains("E")
}

///|
fn equal_numeric_literals(
  left : String,
  right : String,
) -> Bool raise ContractError {
  let a = exact_number(left)
  let b = exact_number(right)
  a.decimal == b.decimal &&
  a.negative == b.negative &&
  a.digits == b.digits &&
  a.power == b.power
}
