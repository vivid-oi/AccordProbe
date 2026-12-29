///|
priv struct Element {
  name : String
  attrs : Map[String, Json]
  children : Map[String, Array[Element]]
  mut text : String
}

///|
fn expanded(n : @xml.XmlName) -> String {
  match n.namespace_uri {
    Some(uri) => "{" + uri + "}" + n.local_name
    None => n.local_name
  }
}

///|
fn xml_root(s : String, path : String) -> Element raise ContractError {
  guard !s.contains("<!DOCTYPE") else {
    raise Invalid(path + ": XML DTD unsupported")
  }
  let reader = @xml.NamespaceReader::from_string(s)
  let stack : Array[Element] = []
  let mut root = None
  while true {
    let ev = reader.read_event() catch {
      _ =>
        raise Invalid(
          path + ": invalid XML at \{reader.line()}:\{reader.column()}",
        )
    }
    match ev.kind {
      Start(el) | Empty(el) => {
        guard stack.length() < 32 else {
          raise Invalid(path + ": XML depth exceeds 32")
        }
        let node : Element = {
          name: expanded(el.name),
          attrs: Map([]),
          children: Map([]),
          text: "",
        }
        for a in el.attributes {
          node.attrs["@" + expanded(a.name)] = Json(a.value)
        }
        if stack.last() is Some(parent) {
          if parent.children.get(node.name) is Some(group) {
            group.push(node)
          } else {
            parent.children[node.name] = [node]
          }
        } else {
          root = Some(node)
        }
        if ev.kind is Start(_) {
          stack.push(node)
        }
      }
      End(_) => ignore(stack.pop())
      Text(t) | CData(t) =>
        if stack.last() is Some(n) {
          n.text += t.trim().to_owned()
        }
      Eof => break
      _ => ()
    }
  }
  guard root is Some(r) else { raise Invalid(path + ": no XML root") }
  r
}

///|
fn has_type_rule(group : Group?) -> Bool {
  group is Some(g) && g.rules.any(r => r is Like(_, _))
}

///|
fn xml_compare(
  e : Element,
  a : Element,
  steps : Array[Step],
  path : String,
  groups : Array[Group],
  strict : Bool,
  out : Array[Mismatch],
  budget : Ref[Int32],
) -> Unit raise ContractError {
  budget.val -= 1 + e.attrs.length()
  if budget.val < 0 {
    raise Invalid(path + ": XML comparison budget exceeded")
  }
  if e.name != a.name {
    out.push({ path, reason: "XML expanded name differs", })
    return
  }
  let active = best_group(groups, steps)
  let typed = has_type_rule(active)
  if active is Some(g) && g.steps.length() == steps.length() {
    let mut count = 0
    for children in a.children.values() {
      count += children.length()
    }
    let mut accepted = !g.any
    for r in g.rules {
      let ok = match r {
        Like(lo, hi) =>
          count >= lo.unwrap_or(0) && count <= hi.unwrap_or(1000000)
        Equal => true
        _ => true // Scalar rules cascade to #text.
      }
      accepted = if g.any { accepted || ok } else { accepted && ok }
    }
    if !accepted {
      out.push({ path, reason: "child count outside bounds", })
    }
  }
  let expected = e.attrs.copy()
  let actual = a.attrs.copy()
  expected["#text"] = Json(e.text)
  actual["#text"] = Json(a.text)
  let ctx : Comparison = {
    index: rule_index(groups),
    strict,
    out,
    steps,
    remaining: budget.val,
  }
  for k, v in expected {
    let p = path + "/" + pointer(k)
    if actual.get(k) is Some(value) {
      steps.push(Field(k))
      ctx.visit(v, value, p)
      ignore(steps.pop())
    } else {
      out.push({ path: p, reason: "missing XML attribute", })
    }
  }
  budget.val = ctx.remaining
  if strict && expected.length() < actual.length() {
    out.push({ path, reason: "extra XML attributes", })
  }
  for key, children in e.children {
    let found = a.children.get(key).unwrap_or([])
    let p = path + "/" + pointer(key)
    steps.push(Field(key))
    // A type rule on the parent or on the elements themselves makes a list of
    // any length above zero. Every item is compared with an example.
    let repeated = typed || has_type_rule(best_group(groups, steps))
    ignore(steps.pop())
    if found.is_empty() {
      out.push({ path: p, reason: "missing XML element", })
    } else if !repeated &&
      (
        found.length() < children.length() ||
        (strict && found.length() > children.length())
      ) {
      out.push({ path: p, reason: "XML child count differs", })
    }
    for i, node in found {
      if !repeated && i >= children.length() {
        break
      }
      steps.push(Field(key))
      xml_compare(
        children.get(i).unwrap_or(children[0]),
        node,
        steps,
        p + "/" + i.to_string(),
        groups,
        strict,
        out,
        budget,
      )
      ignore(steps.pop())
    }
  }
  if strict || typed {
    for k in a.children.keys() {
      if !e.children.contains(k) {
        out.push({
          path: path + "/" + pointer(k),
          reason: "unexpected XML element",
        })
      }
    }
  }
}

///|
fn match_xml(
  expected : String,
  actual : String,
  raw : Map[String, Json],
  strict : Bool,
  out : Array[Mismatch],
) -> Unit raise ContractError {
  let e = xml_root(expected, "/expected/body")
  let a = xml_root(actual, "/actual/body")
  let groups : Array[Group] = []
  for k, v in raw {
    let at = "/matchingRules/body/" + pointer(k)
    let steps = parse_path(k, at)
    // XML siblings are grouped by expanded element name. Repetition does
    // not introduce a JSON array into the element's attribute path.
    let normalized = steps.map(s => if s is AnyIndex { AnyField } else { s })
    let g = compile_group(normalized, v, at)
    if groups.any(other => other.steps == normalized) {
      raise Invalid(at + ": duplicate normalized XML path")
    }
    // Numbers appear in attributes and text, never as the element itself.
    let scalar = match normalized.last() {
      Some(Field(name)) => name.has_prefix("@") || name == "#text"
      Some(AnyField) => true
      _ => false
    }
    groups.push(if scalar { g.over_text() } else { g })
  }
  xml_compare(
    e,
    a,
    [Field(e.name)],
    "/body/" + pointer(e.name),
    groups,
    strict,
    out,
    Ref(100000),
  )
}
