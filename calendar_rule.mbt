///|
fn month_days(y : Int32, m : Int32) -> Int32 {
  match m {
    2 => if y % 4 == 0 && (y % 100 != 0 || y % 400 == 0) { 29 } else { 28 }
    4 | 6 | 9 | 11 => 30
    1 | 3 | 5 | 7 | 8 | 10 | 12 => 31
    _ => 0
  }
}

///|
priv enum CalendarToken {
  Literal(String)
  Digits(String)
  Zone(String)
}

///|
fn calendar_tokens(
  kind : String,
  format : String,
  at : String,
) -> Array[CalendarToken] raise ContractError {
  guard format.length() <= 128 else { raise Invalid(at + ": format too long") }
  let tokens = []
  let mut i = 0
  let mut quoted = false
  let seen : Map[String, Bool] = Map([])
  while i < format.length() {
    let ch = format.code_unit_at(i)
    let start = i
    i += 1
    if ch == '\'' {
      if i < format.length() && format.code_unit_at(i) == '\'' {
        tokens.push(Literal("'"))
        i += 1
      } else {
        quoted = !quoted
      }
    } else if !quoted && ((ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z')) {
      while i < format.length() && format.code_unit_at(i) == ch {
        i += 1
      }
      let key = format[start:i].to_owned()
      let id = match key {
        "yyyy" | "yy" => "year"
        "M" | "MM" | "MMM" | "MMMM" => "MM"
        "d" | "dd" => "dd"
        "H" | "HH" | "h" | "hh" => "HH"
        "a" => "ampm"
        "m" | "mm" => "mm"
        "s" | "ss" => "ss"
        "E" | "EE" | "EEE" | "EEEE" => "weekday"
        "S"
        | "SS"
        | "SSS"
        | "SSSS"
        | "SSSSS"
        | "SSSSSS"
        | "SSSSSSS"
        | "SSSSSSSS"
        | "SSSSSSSSS" => "fraction"
        "X" | "XX" | "XXX" | "Z" => "zone"
        _ => raise Invalid(at + ": unsupported token " + key)
      }
      if seen.contains(id) {
        raise Invalid(at + ": repeated " + id)
      }
      seen[id] = true
      tokens.push(if id == "zone" { Zone(key) } else { Digits(key) })
    } else {
      tokens.push(Literal(format[start:i].to_owned()))
    }
  }
  let date = seen.contains("year") && seen.contains("MM") && seen.contains("dd")
  let time = seen.contains("HH") && seen.contains("mm")
  let twelve = tokens.any(t => t is Digits("h" | "hh"))
  if twelve != seen.contains("ampm") ||
    (kind == "time" && seen.contains("weekday")) ||
    quoted ||
    (kind != "time" && !date) ||
    (kind != "date" && !time) ||
    (kind == "time" && ["year", "MM", "dd"].any(k => seen.contains(k))) ||
    (
      kind == "date" &&
      ["HH", "mm", "ss", "fraction"].any(k => seen.contains(k))
    ) {
    raise Invalid(at + ": incomplete or inconsistent " + kind + " format")
  }
  tokens
}

///|
fn read_digits(s : String, i : Int32, n : Int32) -> Int32 {
  if i < 0 || i + n > s.length() {
    return -1
  }
  let mut value = 0
  for j in i..<(i + n) {
    let d = s.code_unit_at(j)
    if d < '0' || d > '9' {
      return -1
    }
    value = value * 10 + d.to_int() - 48
  }
  value
}

///|
fn valid_calendar(tokens : Array[CalendarToken], s : String) -> Bool {
  let mut i = 0
  let mut weekday = -1
  let mut y = 2000
  let mut m = 1
  let mut d = 1
  for token in tokens {
    match token {
      Literal(text) => {
        if !s[i:].has_prefix(text) {
          return false
        }
        i += text.length()
      }
      Digits(key) => {
        if key == "a" {
          if !s[i:].has_prefix("AM") && !s[i:].has_prefix("PM") {
            return false
          }
          i += 2
          continue
        }
        if key == "MMM" || key == "MMMM" || key.has_prefix("E") {
          let day = key.has_prefix("E")
          let words = if day { week_names } else { month_names }
          let mut found = false
          for j, word in words {
            let name = if key.length() == 4 {
              word
            } else {
              word[:3].to_owned()
            }
            if s[i:].has_prefix(name) {
              if day {
                weekday = j
              } else {
                m = j + 1
              }
              i += name.length()
              found = true
              break
            }
          }
          if !found {
            return false
          }
          continue
        }
        let width = if key.length() == 1 &&
          key != "S" &&
          read_digits(s, i, 2) >= 0 {
          2
        } else {
          key.length()
        }
        let n = read_digits(s, i, width)
        if n < 0 {
          return false
        }
        i += width
        match key {
          "yyyy" => y = n
          "yy" => y = 2000 + n
          "MM" | "M" => m = n
          "dd" | "d" => d = n
          "hh" | "h" => if n < 1 || n > 12 { return false }
          "HH" | "H" => if n > 23 { return false }
          "mm" | "ss" | "m" | "s" => if n > 59 { return false }
          _ => ()
        }
      }
      Zone(key) => {
        if i >= s.length() {
          return false
        }
        let sign = s.code_unit_at(i)
        i += 1
        if sign == 'Z' && key != "Z" {
          continue
        }
        if sign != '+' && sign != '-' {
          return false
        }
        let hours = read_digits(s, i, 2)
        if hours < 0 || hours > 18 {
          return false
        }
        i += 2
        if key == "XXX" {
          if i >= s.length() || s.code_unit_at(i) != ':' {
            return false
          }
          i += 1
        }
        let minutes = read_digits(s, i, 2)
        if key == "X" && minutes < 0 {
          continue
        }
        if minutes < 0 || minutes > 59 || (hours == 18 && minutes != 0) {
          return false
        }
        i += 2
      }
    }
  }
  i == s.length() &&
  y > 0 &&
  d > 0 &&
  d <= month_days(y, m) &&
  (weekday < 0 || weekday == week_day(y, m, d))
}

///|
let month_names : Array[String] = [
  "January", "February", "March", "April", "May", "June", "July", "August", "September",
  "October", "November", "December",
]

///|
let week_names : Array[String] = [
  "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday",
]

///|
fn week_day(y : Int32, m : Int32, d : Int32) -> Int32 {
  let prev = y - 1
  let mut total = 365 * prev + prev / 4 - prev / 100 + prev / 400 + d - 1
  for k in 1..<m {
    total += month_days(y, k)
  }
  total % 7
}
