///|
priv struct RuleNode {
  children : Map[Step, RuleNode]
  mut terminal : Int32?
}

///|
priv struct RuleIndex {
  root : RuleNode
  groups : Array[Group]
}

///|
fn rule_index(groups : Array[Group]) -> RuleIndex {
  let root : RuleNode = { children: Map([]), terminal: None, }
  for id, g in groups {
    let mut node = root
    for step in g.steps {
      if !node.children.contains(step) {
        node.children[step] = { children: Map([]), terminal: None, }
      }
      node = node.children[step]
    }
    if node.terminal is None {
      node.terminal = Some(id)
    }
  }
  { root, groups, }
}

///|
priv struct Winner {
  mut score : Int32
  mut depth : Int32
  mut id : Int32
}

///|
/// Exact edges contribute one bit to the logarithm of the Pact path weight.
/// Prefix terminals remain candidates when a more specific branch runs out.
fn RuleNode::search(
  self : RuleNode,
  path : Array[Step],
  i : Int32,
  score : Int32,
  best : Winner,
) -> Unit {
  if self.terminal is Some(id) &&
    (
      score > best.score ||
      (
        score == best.score &&
        (i > best.depth || (i == best.depth && id < best.id))
      )
    ) {
    best.score = score
    best.depth = i
    best.id = id
  }
  if i >= path.length() || self.children.is_empty() {
    return
  }
  let step = path[i]
  if self.children.get(step) is Some(child) {
    child.search(path, i + 1, score + 1, best)
  }
  let wildcard : Step = match step {
    Field(_) => AnyField
    Index(_) => AnyIndex
    _ => return
  }
  if score + path.length() - i - 1 >= best.score &&
    self.children.get(wildcard) is Some(child) {
    child.search(path, i + 1, score, best)
  }
}

///|
fn RuleIndex::select(self : RuleIndex, path : Array[Step]) -> Group? {
  if self.groups.is_empty() {
    return None
  }
  let best : Winner = { score: -1, depth: -1, id: -1, }
  self.root.search(path, 0, 0, best)
  if best.id < 0 {
    None
  } else {
    Some(self.groups[best.id])
  }
}
