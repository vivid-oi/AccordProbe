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
  let hour = clock.seconds / 3600
  let twelve = (hour + 11) % 12 + 1
  let weekday = week_names[week_day(clock.year, clock.month, clock.day)]
  let month = month_names[clock.month - 1]
  let parts : Map[String, String] = {
    "yyyy": year,
    "M": clock.month.to_string(),
    "MMM": month[:3].to_owned(),
    "MMMM": month,
    "d": clock.day.to_string(),
    "EEEE": weekday,
    "h": twelve.to_string(),
    "hh": padded(twelve, 2),
    "H": hour.to_string(),
    "a": if hour < 12 {
      "AM"
    } else {
      "PM"
    },
    "m": (clock.seconds / 60 % 60).to_string(),
    "s": (clock.seconds % 60).to_string(),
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
  for key in ["E", "EE", "EEE"] {
    parts[key] = weekday[:3].to_owned()
  }
  for width in 4..<=9 {
    parts["SSSSSSSSS"[:width].to_owned()] = (ms + "000000")[:width].to_owned()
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
