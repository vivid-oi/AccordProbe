///|
priv struct CivilClock {
  mut year : Int32
  mut month : Int32
  mut day : Int32
  mut seconds : Int32
  mut ms : Int32
  offset : String
}

///|
fn padded(n : Int32, width : Int32) -> String {
  let s = n.to_string()
  String::from_array(Array::make(Int32::max(0, width - s.length()), '0')) + s
}

///|
fn CivilClock::months(
  self : CivilClock,
  n : Int32,
  at : String,
) -> Unit raise ContractError {
  let total = (self.year - 1) * 12 + self.month - 1 + n
  guard total >= 0 && total < 9999 * 12 else {
    raise Invalid(at + ": year outside 0001..9999")
  }
  self.year = total / 12 + 1
  self.month = total % 12 + 1
  self.day = Int32::min(self.day, month_days(self.year, self.month))
}

///|
fn CivilClock::days(
  self : CivilClock,
  delta : Int32,
  at : String,
) -> Unit raise ContractError {
  let mut d = self.day + delta
  while d < 1 {
    self.months(-1, at)
    d += month_days(self.year, self.month)
  }
  while d > month_days(self.year, self.month) {
    d -= month_days(self.year, self.month)
    self.months(1, at)
  }
  self.day = d
}

///|
fn CivilClock::adjust(
  self : CivilClock,
  amount : Int32,
  unit : String,
  at : String,
) -> Unit raise ContractError {
  match unit {
    "year" | "years" => self.months(amount * 12, at)
    "month" | "months" => self.months(amount, at)
    "week" | "weeks" => self.days(amount * 7, at)
    "day" | "days" => self.days(amount, at)
    _ => {
      let scale = match unit {
        "hour" | "hours" => 3600000L
        "minute" | "minutes" => 60000L
        "second" | "seconds" => 1000L
        "millisecond" | "milliseconds" => 1L
        _ => raise Invalid(at + ": unknown time unit " + unit)
      }
      let t = self.seconds.to_int64() * 1000L +
        self.ms.to_int64() +
        amount.to_int64() * scale
      let remainder = (t % 86400000L + 86400000L) % 86400000L
      self.days(((t - remainder) / 86400000L).to_int(), at)
      self.seconds = remainder.to_int() / 1000
      self.ms = remainder.to_int() % 1000
    }
  }
}

///|
fn CivilClock::apply(
  self : CivilClock,
  expression : String,
  at : String,
) -> Unit raise ContractError {
  guard expression.length() <= 256 else {
    raise Invalid(at + ": expression exceeds 256 units")
  }
  let s = expression.trim().to_owned()
  let mut i = 0
  while i < s.length() && s.code_unit_at(i) >= 'a' && s.code_unit_at(i) <= 'z' {
    i += 1
  }
  let anchor = s[:i].to_owned()
  match anchor {
    "today" | "now" | "" => ()
    "tomorrow" => self.days(1, at)
    "yesterday" => self.days(-1, at)
    "midnight" | "noon" => {
      self.seconds = if anchor == "noon" { 43200 } else { 0 }
      self.ms = 0
    }
    _ => raise Invalid(at + ": unsupported anchor " + anchor)
  }
  while i < s.length() {
    while i < s.length() && s.code_unit_at(i) == ' ' {
      i += 1
    }
    guard i < s.length() &&
      (s.code_unit_at(i) == '+' || s.code_unit_at(i) == '-') else {
      raise Invalid(at + ": expected + or - at \{i}")
    }
    let sign = if s.code_unit_at(i) == '+' { 1 } else { -1 }
    i += 1
    while i < s.length() && s.code_unit_at(i) == ' ' {
      i += 1
    }
    let start = i
    while i < s.length() && s.code_unit_at(i) >= '0' && s.code_unit_at(i) <= '9' {
      i += 1
    }
    guard i > start && i - start <= 5 else {
      raise Invalid(at + ": expected 1..5 digits at \{start}")
    }
    let amount = read_digits(s, start, i - start)
    while i < s.length() && s.code_unit_at(i) == ' ' {
      i += 1
    }
    let pos = i
    while i < s.length() && s.code_unit_at(i) >= 'a' && s.code_unit_at(i) <= 'z' {
      i += 1
    }
    self.adjust(amount * sign, s[pos:i].to_owned(), at)
  }
}

///|
fn relative_clock(
  now : String,
  expr : String,
  at : String,
) -> CivilClock raise ContractError {
  let fractional = now.length() > 19 && now.code_unit_at(19) == '.'
  let fmt = if fractional {
    "yyyy-MM-dd'T'HH:mm:ss.SSSXXX"
  } else {
    "yyyy-MM-dd'T'HH:mm:ssXXX"
  }
  guard valid_calendar(calendar_tokens("datetime", fmt, at), now) else {
    raise Invalid(at + ": expected ISO clock with Z or numeric offset")
  }
  let index = if fractional { 23 } else { 19 }
  let clock : CivilClock = {
    year: read_digits(now, 0, 4),
    month: read_digits(now, 5, 2),
    day: read_digits(now, 8, 2),
    seconds: read_digits(now, 11, 2) * 3600 +
    read_digits(now, 14, 2) * 60 +
    read_digits(now, 17, 2),
    ms: if fractional {
      read_digits(now, 20, 3)
    } else {
      0
    },
    offset: now[index:].to_owned(),
  }
  clock.apply(expr, at + "/expression")
  clock
}
