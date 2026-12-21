///|
priv struct CivilClock {
  mut year : Int32
  mut month : Int32
  mut day : Int32
  mut seconds : Int32
  mut ms : Int32
  mut offset : String
  zone : @tz.Tz?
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
    "fortnight" | "fortnights" => self.days(amount * 14, at)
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
  let raw = expression.trim().to_owned().to_lower()
  let s = if raw.has_prefix("next ") || raw.has_prefix("last ") {
    let positive = raw.has_prefix("next ")
    let tail = raw[5:].trim().to_owned()
    let mut end = 0
    while end < tail.length() &&
          tail.code_unit_at(end) >= 'a' &&
          tail.code_unit_at(end) <= 'z' {
      end += 1
    }
    let name = tail[:end].to_owned()
    let mut adjustment = "1 " + name
    for j, day in week_names {
      if day.to_lower() == name || day[:3].to_owned().to_lower() == name {
        let delta = j - week_day(self.year, self.month, self.day)
        adjustment = (((if positive { delta } else { -delta }) + 6) % 7 + 1).to_string() +
          " days"
      }
    }
    for j, month in month_names {
      if month.to_lower() == name || month[:3].to_owned().to_lower() == name {
        let delta = j + 1 - self.month
        adjustment = (((if positive { delta } else { -delta }) + 11) % 12 + 1).to_string() +
          " months"
      }
    }
    (if positive { "+" } else { "-" }) + adjustment + tail[end:].to_owned()
  } else {
    raw
  }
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
  self.resolve_wall(at, false)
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
    let unit = s[pos:i].to_owned()
    let before = self.local_stamp()
    self.adjust(amount * sign, unit, at)
    if self.zone is Some(zone) {
      match unit {
        "month"
        | "months"
        | "day"
        | "days"
        | "year"
        | "years"
        | "week"
        | "weeks"
        | "fortnight"
        | "fortnights" => self.resolve_wall(at, false)
        _ => {
          let previous = zone
            .offset_from_utc_extrapolated(
              @tz.NaiveDateTime::from_timestamp(
                before - offset_seconds(self.offset).to_int64(),
              ),
            )
            .offset_sec()
          let instant = self.local_stamp() - previous.to_int64()
          let after = zone
            .offset_from_utc_extrapolated(
              @tz.NaiveDateTime::from_timestamp(instant),
            )
            .offset_sec()
          self.adjust(after - previous, "seconds", at)
          self.offset = offset_name(after, at)
        }
      }
    }
  }
}

///|
fn relative_clock(
  now : String,
  expr : String,
  at : String,
) -> CivilClock raise ContractError {
  let (now, zone) = if now.contains("[") {
    let parts = now.split("[").collect()
    guard parts.length() == 2 && parts[1].has_suffix("]") else {
      raise Invalid(at + ": invalid zone suffix")
    }
    let name = parts[1].to_owned()
    guard @tz.Tz::from_str(name[:name.length() - 1].to_owned()) is Some(z) else {
      raise Invalid(at + ": unknown IANA zone")
    }
    (parts[0].to_owned(), Some(z))
  } else {
    (now, None)
  }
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
    zone,
    offset: now[index:].to_owned(),
  }
  clock.resolve_wall(at, true)
  clock.apply(expr, at + "/expression")
  clock
}

///|
fn offset_seconds(s : String) -> Int32 {
  if s == "Z" {
    return 0
  }
  (if s.has_prefix("-") { -1 } else { 1 }) *
  (read_digits(s, 1, 2) * 3600 + read_digits(s, 4, 2) * 60)
}

///|
fn offset_name(seconds : Int32, at : String) -> String raise ContractError {
  if seconds % 60 != 0 || seconds.abs() > 64800 {
    raise Invalid(at + ": offset outside minute precision")
  }
  let minutes = seconds.abs() / 60
  (if seconds < 0 { "-" } else { "+" }) +
  padded(minutes / 60, 2) +
  ":" +
  padded(minutes % 60, 2)
}

///|
fn CivilClock::local_stamp(self : CivilClock) -> Int64 {
  @tz.NaiveDateTime::make(
    self.year.to_int64(),
    self.month.to_int64(),
    self.day.to_int64(),
    (self.seconds / 3600).to_int64(),
    (self.seconds / 60 % 60).to_int64(),
    (self.seconds % 60).to_int64(),
  ).timestamp()
}

///|
fn CivilClock::resolve_wall(
  self : CivilClock,
  at : String,
  initial : Bool,
) -> Unit raise ContractError {
  guard self.zone is Some(zone) else { return }
  let supplied = offset_seconds(self.offset)
  let wall = @tz.NaiveDateTime::from_timestamp(self.local_stamp())
  let offset = match zone.offset_from_local_extrapolated(wall) {
    Single(v) => v.offset_sec()
    Ambiguous(a, b) => {
      guard supplied == a.offset_sec() || supplied == b.offset_sec() else {
        raise Invalid(at + ": ambiguous wall time")
      }
      supplied
    }
    None => raise Invalid(at + ": nonexistent wall time in DST gap")
  }
  if initial && supplied != offset {
    raise Invalid(at + ": numeric offset disagrees with zone")
  }
  self.offset = offset_name(offset, at)
}
