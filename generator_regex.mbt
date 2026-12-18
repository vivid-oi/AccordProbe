///|
priv struct Sampler {
  chars : Array[Char]
  mut pos : Int32
  rng : @random.Rand
  at : String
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
      if self.chars.get(self.pos) == Some('?') {
        self.pos += 1
        guard self.take() == ':' else {
          raise Invalid(self.at + ": unsupported generator modifier")
        }
      }
      atom = self.sample()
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
        ignore(self.take())
      }
      let fragment = String::from_array(self.chars[start:self.pos].to_owned())
      let r = compile_pact_regex(fragment, self.at)
      let alphabet = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 !\"#$%&'()*+,-./:;<=>?@[\\]^_\u0060{|}~\t\n\r"
        .to_array()
        .filter(ch => r.execute(ch.to_string()) is Some(_))
      guard !alphabet.is_empty() else {
        raise Invalid(self.at + ": generator class needs an ASCII witness")
      }
      atom = alphabet[self.rng.int(limit=alphabet.length())].to_string()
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
  let check = compile_pact_regex(p, at)
  let parser : Sampler = { chars: p.to_array(), pos: 0, rng, at, }
  let result = parser.sample()
  guard check.execute(result) is Some(_) else {
    raise Invalid(at + ": could not generate a matching string")
  }
  result
}
