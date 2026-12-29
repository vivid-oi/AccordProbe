///|
fn write_xml_text(out : StringBuilder, text : String) -> Unit {
  for c in text {
    match c {
      '&' => out.write_string("&amp;")
      '<' => out.write_string("&lt;")
      '>' => out.write_string("&gt;")
      '"' => out.write_string("&quot;")
      '\'' => out.write_string("&apos;")
      '\n' => out.write_string("&#10;")
      '\r' => out.write_string("&#13;")
      '\t' => out.write_string("&#9;")
      _ => {
        let code = c.to_int()
        if code < 32 ||
          (code >= 0xd800 && code <= 0xdfff) ||
          code == 0xfffe ||
          code == 0xffff {
          out.write_string("[XML character " + code.to_string() + "]")
        } else {
          out.write_char(c)
        }
      }
    }
  }
}

///|
// Reserve the marker prefix in identities. Code point 91 is a printable '['
// and can never be emitted by write_xml_text for an illegal XML character.
// This encoding depends only on the name, even after filtering or reordering.
fn write_xml_name(out : StringBuilder, name : String) -> Unit {
  write_xml_text(
    out,
    name.replace_all(
      old="[XML character ",
      new="[XML character 91]XML character ",
    ),
  )
}

///|
/// Serialize a finished session as UTF-8 JUnit XML. Execution errors take
/// precedence over mismatches while retaining both in the testcase details.
pub fn Session::junit(self : Session) -> String raise ContractError {
  if self.phase != 3 {
    raise Invalid("session has pending work")
  }
  guard self.contract.source
    is {
      "consumer": { "name": String(consumer), .. },
      "provider": { "name": String(provider), .. },
      ..
    } else {
    abort("compiled contract")
  }
  let suite = consumer + " -> " + provider
  render_suite(suite, self.reports)
}

///|
/// Tell interactions that share a description apart by their state names, then
/// by an ordinal where only the state parameters differ.
fn case_labels(reports : Array[Json]) -> Array[String] {
  let shared : Map[String, Int32] = Map([])
  let cases = reports.map(report => {
    guard report
      is { "description": String(name), "provider_states": Array(states), .. } else {
      abort("invalid internal report")
    }
    shared[name] = shared.get(name).unwrap_or(0) + 1
    (name, states.map(scalar_text))
  })
  let used : Map[String, Int32] = Map([])
  cases.map(item => {
    let (name, states) = item
    let label = if shared[name] == 1 {
      name
    } else if states.is_empty() {
      name + " (no provider state)"
    } else {
      name + " (given " + states.join(", ") + ")"
    }
    let count = used.get(label).unwrap_or(0) + 1
    used[label] = count
    if count == 1 {
      label
    } else {
      label + " #\{count}"
    }
  })
}

///|
fn render_suite(suite : String, reports : Array[Json]) -> String {
  let mut failures = 0
  let mut errors = 0
  let cases = StringBuilder()
  let labels = case_labels(reports)
  for index, report in reports {
    guard report is { "errors": Array(issues), "mismatches": Array(diffs), .. } else {
      abort("invalid internal report")
    }
    cases.write_string("    <testcase classname=\"")
    write_xml_name(cases, suite)
    cases.write_string("\" name=\"")
    write_xml_name(cases, labels[index])
    if issues.is_empty() && diffs.is_empty() {
      cases.write_string("\"/>\n")
      continue
    }
    let (tag, message) = if !issues.is_empty() {
      errors += 1
      ("error", "execution error")
    } else {
      failures += 1
      ("failure", "contract mismatch")
    }
    cases.write_string("\">\n      <" + tag + " message=\"" + message + "\">")
    for issue in issues {
      guard issue is String(text) else { abort("invalid internal error") }
      write_xml_text(cases, text + "\n")
    }
    for diff in diffs {
      guard diff is { "path": String(path), "reason": String(reason), .. } else {
        abort("invalid internal mismatch")
      }
      write_xml_text(cases, path + ": " + reason + "\n")
    }
    cases.write_string("</" + tag + ">\n    </testcase>\n")
  }
  let out = StringBuilder()
  out.write_string(
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<testsuites>\n  <testsuite name=\"",
  )
  write_xml_name(out, suite)
  out.write_string(
    "\" tests=\"" +
    reports.length().to_string() +
    "\" failures=\"" +
    failures.to_string() +
    "\" errors=\"" +
    errors.to_string() +
    "\">\n",
  )
  out.write_string(cases.to_string())
  out.write_string("  </testsuite>\n</testsuites>\n")
  out.to_string()
}
