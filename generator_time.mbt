///|
fn calendar(
  clock : CivilClock,
  format : String,
  at : String,
) -> String raise ContractError {
  let ms = padded(clock.ms, 3)
  let year = padded(clock.year, 4)
  let z = clock.offset
  let compact = if z == "Z" { "+0000" } else { z.replace_all(old=":", new="") }
  let zero = compact == "+0000" || compact == "-0000"
  let parts : Map[String, String] = {
    "yyyy": year,
    "yy": year[2:].to_owned(),
    "MM": padded(clock.month, 2),
    "dd": padded(clock.day, 2),
    "HH": padded(clock.seconds / 3600, 2),
    "mm": padded(clock.seconds / 60 % 60, 2),
    "ss": padded(clock.seconds % 60, 2),
    "SSS": ms,
    "SS": ms[:2].to_owned(),
    "S": ms[:1].to_owned(),
    "X": if zero {
      "Z"
    } else if compact.has_suffix("00") {
      compact[:3].to_owned()
    } else {
      compact
    },
    "XX": if zero {
      "Z"
    } else {
      compact
    },
    "XXX": if zero {
      "Z"
    } else {
      z
    },
    "Z": compact,
  }
  guard !format.is_empty() && format.length() <= 128 else {
    raise Invalid(at + ": invalid time format size")
  }
  let mut i = 0
  let mut result = ""
  let mut quoted = false
  while i < format.length() {
    let ch = format.code_unit_at(i)
    let start = i
    i += 1
    if ch == '\'' {
      if i < format.length() && format.code_unit_at(i) == '\'' {
        result += "'"
        i += 1
      } else {
        quoted = !quoted
      }
    } else if !quoted && ((ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z')) {
      while i < format.length() && format.code_unit_at(i) == ch {
        i += 1
      }
      let key = format[start:i].to_owned()
      guard parts.get(key) is Some(v) else {
        raise Invalid(at + ": unsupported time format token " + key)
      }
      result += v
    } else {
      result += format[start:i].to_owned()
    }
  }
  guard !quoted else { raise Invalid(at + ": unterminated quoted literal") }
  result
}
