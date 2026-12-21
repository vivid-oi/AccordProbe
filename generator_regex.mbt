///|
priv struct Sampler {
  chars : Array[Char]
  mut pos : Int32
  rng : @random.Rand
  at : String
  captures : Array[String]
  alphabet : Map[String, Array[Char]]
}

///|
fn Sampler::take(self : Sampler) -> Char raise ContractError {
  guard self.chars.get(self.pos) is Some(c) else {
    raise Invalid(self.at + ": incomplete regex")
  }
  self.pos += 1
  c
}

///|
fn Sampler::count(self : Sampler) -> Int32 {
  let mut n = 0
  while self.chars.get(self.pos) is Some(c) && c >= '0' && c <= '9' {
    n = n * 10 + c.to_int() - 48
    self.pos += 1
  }
  n
}

///|
fn Sampler::sample(self : Sampler) -> String raise ContractError {
  let alternatives = []
  let mut text = ""
  while self.pos < self.chars.length() {
    let c = self.take()
    if c == ')' {
      break
    }
    if c == '|' {
      alternatives.push(text)
      text = ""
      continue
    }
    if c == '^' || c == '$' {
      continue
    }
    let mut atom = ""
    if c == '(' {
      let mut assertion = false
      let slot = self.captures.length()
      let capture = self.chars.get(self.pos) != Some('?')
      if capture {
        self.captures.push("")
      } else {
        self.pos += 1
        match self.take() {
          ':' => ()
          '=' | '!' => assertion = true
          '<' => {
            ignore(self.take())
            assertion = true
          }
          'i' | 'm' | 's' => if self.take() == ')' { continue }
          _ => raise Invalid(self.at + ": unsupported generator modifier")
        }
      }
      let group = self.sample()
      if capture {
        self.captures[slot] = group
      }
      if !assertion {
        atom = group
      }
    } else if c == '[' || c == '\\' || c == '.' {
      let start = self.pos - 1
      if c == '[' {
        while true {
          let ch = self.take()
          if ch == ']' {
            break
          }
          if ch == '\\' {
            ignore(self.take())
          }
        }
      } else if c == '\\' {
        let op = self.take()
        if op == 'A' || op == 'z' || op == 'b' || op == 'B' {
          continue
        }
        if op >= '1' && op <= '9' {
          guard self.captures.get(op.to_int() - 49) is Some(v) else {
            raise Invalid(self.at + ": invalid capture")
          }
          atom = v
        }
        if op == 'p' || op == 'P' {
          while self.take() != '}' {

          }
        }
      }
      if self.chars[start] == '[' ||
        self.chars[start] == '.' ||
        !(self.chars[start + 1] >= '1' && self.chars[start + 1] <= '9') {
        let fragment = String::from_array(self.chars[start:self.pos].to_owned())
        let alphabet = if self.alphabet.get(fragment) is Some(cached) {
          cached
        } else {
          let r = unicode_pattern(fragment, self.at)
          let pool = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 !\"#$%&'()*+,-./:;<=>?@[\\]^_\u0060{|}~\t\n\r".to_array()
          for
            ch in ("茶語猫αΣδЖяईאش๗ǆé́١　🙂" + fragment).to_array() {
            pool.push(ch)
          }
          let choices = []
          for ch in pool {
            if (r.full(ch.to_string(), limit=10000) catch {
                _ => raise Invalid(self.at + ": class budget exceeded")
              })
              is Some(_) {
              choices.push(ch)
            }
          }
          self.alphabet[fragment] = choices
          choices
        }
        guard !alphabet.is_empty() else {
          raise Invalid(
            self.at +
            ": generator class has no witness in the sampling alphabet",
          )
        }
        atom = alphabet[self.rng.int(limit=alphabet.length())].to_string()
      }
    } else {
      atom = c.to_string()
    }
    let mut lo = 1
    let mut hi = 1
    match self.chars.get(self.pos) {
      Some('?' | '*' | '+' as op) => {
        self.pos += 1
        lo = if op == '+' { 1 } else { 0 }
        hi = if op == '?' { 1 } else { 8 }
      }
      Some('{') => {
        self.pos += 1
        lo = self.count()
        hi = lo
        if self.chars.get(self.pos) == Some(',') {
          self.pos += 1
          hi = if self.chars.get(self.pos) == Some('}') {
            lo + 8
          } else {
            self.count()
          }
        }
        guard self.take() == '}' && hi >= lo else {
          raise Invalid(self.at + ": invalid quantifier")
        }
      }
      _ => ()
    }
    if self.chars.get(self.pos) == Some('?') {
      self.pos += 1
    }
    let n = lo + self.rng.int(limit=hi - lo + 1)
    guard text.length() + atom.length() * n <= 4096 else {
      raise Invalid(self.at + ": generated regex exceeds 4096 units")
    }
    for _ in 0..<n {
      text += atom
    }
  }
  alternatives.push(text)
  alternatives[self.rng.int(limit=alternatives.length())]
}

///|
fn generate_regex(
  p : String,
  rng : @random.Rand,
  at : String,
) -> String raise ContractError {
  let check = unicode_pattern(p, at)
  let chars = p.to_array()
  let alphabet = Map([])
  for _ in 0..<16 {
    let parser : Sampler = { chars, pos: 0, rng, at, captures: [], alphabet, }
    let result = parser.sample()
    if (check.full(result, limit=1000000) catch {
        _ => raise Invalid(at + ": regex execution budget exceeded")
      })
      is Some(_) {
      return result
    }
  }
  raise Invalid(at + ": no verified witness in 16 attempts")
}
