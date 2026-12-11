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
  let chars = pattern.to_array()
  let translated = StringBuilder()
  let mut in_class = false
  let mut repeat_total = 0
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    let next = chars.get(i + 1)
    match c {
      '\\' => {
        guard next is Some(escaped) &&
          (
            escaped == 'n' ||
            escaped == 'r' ||
            escaped == 't' ||
            "\\.^$|?*+()[]-".contains(escaped.to_string())
          ) else {
          raise Invalid(path + ": unsupported regex escape")
        }
        translated.write_char(c)
        translated.write_char(escaped)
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
      '(' if !in_class && next == Some('?') && chars.get(i + 2) != Some(':') =>
        raise Invalid(path + ": unsupported regex group or modifier")
      '{' if !in_class => {
        if chars.get(i - 1) == Some(')') {
          raise Invalid(
            path + ": counted repetition of regex groups is unsupported",
          )
        }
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
        repeat_total += Int32::max(largest, bound)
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
