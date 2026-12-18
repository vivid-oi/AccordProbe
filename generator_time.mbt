///|
/// Use an injected UTC clock so recorded replays don't depend on a host timezone.
fn calendar(
  now : String,
  format : String,
  at : String,
) -> String raise ContractError {
  guard re"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]{3})?Z$".execute(
      now,
    )
    is Some(_) else {
    raise Invalid(at + ": expected UTC yyyy-MM-ddTHH:mm:ss[.SSS]Z")
  }
  fn digits(start : Int32, end : Int32) -> Int32 {
    let mut n = 0
    for i in start..<end {
      n = n * 10 + now.code_unit_at(i).to_int() - 48
    }
    n
  }
  let year = digits(0, 4)
  let month = digits(5, 7)
  let day = digits(8, 10)
  let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
  let days = [
    31,
    if leap {
      29
    } else {
      28
    },
    31,
    30,
    31,
    30,
    31,
    31,
    30,
    31,
    30,
    31,
  ]
  guard month >= 1 &&
    month <= 12 &&
    day >= 1 &&
    day <= days[month - 1] &&
    digits(11, 13) < 24 &&
    digits(14, 16) < 60 &&
    digits(17, 19) < 60 else {
    raise Invalid(at + ": invalid UTC calendar value")
  }
  let ms = if now.length() == 24 { now[20:23].to_owned() } else { "000" }
  let parts : Map[String, String] = {
    "yyyy": now[:4].to_owned(),
    "yy": now[2:4].to_owned(),
    "MM": now[5:7].to_owned(),
    "dd": now[8:10].to_owned(),
    "HH": now[11:13].to_owned(),
    "mm": now[14:16].to_owned(),
    "ss": now[17:19].to_owned(),
    "SSS": ms,
    "S": ms[:1].to_owned(),
    "SS": ms[:2].to_owned(),
    "X": "Z",
    "XX": "Z",
    "XXX": "Z",
    "Z": "+0000",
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
