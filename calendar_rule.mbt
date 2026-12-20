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
        "MM" | "dd" | "HH" | "mm" | "ss" => key
        "S" | "SS" | "SSS" => "fraction"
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
  if quoted ||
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
        let n = read_digits(s, i, key.length())
        if n < 0 {
          return false
        }
        i += key.length()
        match key {
          "yyyy" => y = n
          "yy" => y = 2000 + n
          "MM" => m = n
          "dd" => d = n
          "HH" => if n > 23 { return false }
          "mm" | "ss" => if n > 59 { return false }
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
  i == s.length() && y > 0 && d > 0 && d <= month_days(y, m)
}
