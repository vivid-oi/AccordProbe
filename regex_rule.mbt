///|
// Restrict the dynamic MoonBit regex to the common intersection with Pact's
// Rust engine. Reject dialect-specific syntax rather than changing its meaning.
fn compile_pact_regex(
  pattern : String,
  path : String,
) -> @string.Regex raise ContractError {
  if pattern.length() > 512 {
    raise Invalid(path + ": regex exceeds 512 code units")
  }
  let source = if pattern.has_prefix("(?i)") {
    "(?i:" + pattern[4:].to_owned() + ")"
  } else {
    pattern
  }
  let chars = source.to_array()
  let sizes = [0]
  let translated = StringBuilder()
  let mut in_class = false
  let mut repeat_total = 0
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    let next = chars.get(i + 1)
    match c {
      '\\' => {
        guard next is Some(escaped) else {
          raise Invalid(path + ": trailing escape")
        }
        let range = match escaped {
          'd' | 'D' => "0-9"
          'w' | 'W' => "A-Za-z0-9_"
          's' | 'S' => " \\t\\n\\r\\f\\v"
          _ => ""
        }
        if !range.is_empty() {
          let negative = escaped >= 'A' && escaped <= 'Z'
          guard !negative || !in_class else {
            raise Invalid(path + ": nested complement unsupported")
          }
          translated.write_string(
            if in_class {
              range
            } else if negative {
              "[^" + range + "]"
            } else {
              "[" + range + "]"
            },
          )
        } else if escaped == '/' {
          translated.write_char('/')
        } else if !in_class && (escaped == 'A' || escaped == 'z') {
          translated.write_char(if escaped == 'A' { '^' } else { '$' })
        } else if "\\.^$|?*+()[]{}-nrtfvbB".contains(escaped.to_string()) &&
          !(in_class && (escaped == 'b' || escaped == 'B')) {
          translated.write_char(c)
          translated.write_char(escaped)
        } else {
          raise Invalid(path + ": unsupported regex escape")
        }
        i += 2
        continue
      }
      '[' => {
        if in_class {
          raise Invalid(
            path + ": nested regex character classes are unsupported",
          )
        }
        in_class = true
        translated.write_char(c)
      }
      ']' => {
        in_class = false
        translated.write_char(c)
      }
      '.' if !in_class => translated.write_string("[^\\n]")
      '(' if !in_class => {
        if next == Some('?') &&
          chars.get(i + 2) != Some(':') &&
          !(chars.get(i + 2) == Some('i') && chars.get(i + 3) == Some(':')) {
          raise Invalid(path + ": unsupported regex group or modifier")
        }
        sizes.push(repeat_total)
        translated.write_char(c)
      }
      ')' if !in_class => {
        guard sizes.length() > 1 else {
          raise Invalid(path + ": unmatched group")
        }
        let start = sizes.pop().unwrap()
        if next == Some('{') {
          sizes[0] = repeat_total - start + 1
        }
        translated.write_char(c)
      }
      '-' if in_class && (chars.get(i - 1) == Some('[') || next == Some(']')) =>
        translated.write_string("\\-")
      '{' if !in_class => {
        let mut j = i + 1
        let mut bound = 0
        let mut largest = 0
        while j < chars.length() && chars[j] != '}' {
          let digit = chars[j]
          if digit == ',' {
            largest = Int32::max(largest, bound)
            bound = 0
          } else if digit >= '0' && digit <= '9' {
            bound = bound * 10 + digit.to_int() - 48
            if bound > 64 {
              raise Invalid(path + ": regex repeat count exceeds 64")
            }
          } else {
            raise Invalid(path + ": invalid regex repeat count")
          }
          j += 1
        }
        repeat_total += Int32::max(largest, bound) *
          (if chars.get(i - 1) == Some(')') { sizes[0] } else { 1 })
        if repeat_total > 256 {
          raise Invalid(path + ": regex repeat budget exceeds 256")
        }
        translated.write_char(c)
      }
      '&' | '-' | '~' if in_class && next == Some(c) =>
        raise Invalid(
          path + ": regex character class set operations are unsupported",
        )
      _ => translated.write_char(c)
    }
    i += 1
  }
  @string.Regex::Regex(translated.to_string()) catch {
    _ => raise Invalid(path + ": invalid or unsupported regex pattern")
  }
}

///|
/// Validate structural limits before passing Unicode escapes to the matcher.
/// Substitute a single atom for properties only during budget validation.
fn unicode_pattern(
  pattern : String,
  path : String,
) -> @moonregex.Pattern raise ContractError {
  guard pattern.length() <= 512 else {
    raise Invalid(path + ": regex exceeds 512 code units")
  }
  let chars = pattern.to_array()
  let shape = StringBuilder()
  let mut inside = false
  let mut captures = 0
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    i += 1
    if c == '[' {
      inside = true
    }
    if c == ']' {
      inside = false
    }
    if !inside && c == '(' {
      if chars.get(i) != Some('?') {
        captures += 1
      } else {
        let op = chars.get(i + 1)
        let behind = op == Some('<') &&
          (chars.get(i + 2) == Some('=') || chars.get(i + 2) == Some('!'))
        if behind || op == Some('=') || op == Some('!') {
          shape.write_string("(?:")
          i += if behind { 3 } else { 2 }
          continue
        }
        if i == 1 &&
          (op == Some('m') || op == Some('s')) &&
          chars.get(i + 2) == Some(')') {
          i += 3
          continue
        }
      }
    }
    if c != '\\' {
      shape.write_char(c)
      continue
    }
    guard chars.get(i) is Some(op) else {
      raise Invalid(path + ": trailing escape")
    }
    i += 1
    if !inside && op >= '1' && op <= '9' {
      guard op.to_int() - 48 <= captures else {
        raise Invalid(path + ": unknown capture")
      }
      shape.write_char('x')
    } else if op == 'p' || op == 'P' {
      guard chars.get(i) == Some('{') else {
        raise Invalid(path + ": expected property in braces")
      }
      i += 1
      let start = i
      while i < chars.length() && chars[i] != '}' {
        let ch = chars[i]
        guard (ch >= 'a' && ch <= 'z') ||
          (ch >= 'A' && ch <= 'Z') ||
          (ch >= '0' && ch <= '9') ||
          ch == '_' ||
          ch == '=' else {
          raise Invalid(path + ": invalid Unicode property")
        }
        i += 1
      }
      guard i > start && i < chars.length() else {
        raise Invalid(path + ": incomplete Unicode property")
      }
      i += 1
      shape.write_char('x')
    } else {
      shape.write_char('\\')
      shape.write_char(op)
    }
  }
  ignore(compile_pact_regex(shape.to_string(), path))
  @moonregex.compile(pattern) catch {
    _ => raise Invalid(path + ": invalid Unicode pattern")
  }
}
