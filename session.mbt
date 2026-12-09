///|
pub(all) enum Action {
  Setup(String, Json)
  // GET with the encoded origin-relative target.
  Send(String)
  // POST with the encoded target and UTF-8 JSON document.
  PostJson(String, String)
  Cleanup(String, Json)
  Done
}

///|
pub(all) enum Event {
  Ack
  Response(Int32, String, String)
  Failed(String)
}

///|
/// A sequential runner independent of an I/O backend. Only accept() mutates it;
/// invalid event kinds leave the pending action unchanged.
pub struct Session {
  priv contract : Contract
  priv mut index : Int32
  priv mut phase : Int32
  priv mut attempted : Int32
  priv mut remaining : Int32
  priv mut stop : Bool
  priv mut mismatches : Array[Mismatch]
  priv mut errors : Array[String]
  priv reports : Array[Json]
}

///|
pub fn Session::new(contract : Contract) -> Session {
  let s = {
    contract,
    index: 0,
    phase: 0,
    attempted: 0,
    remaining: 0,
    stop: false,
    mismatches: [],
    errors: [],
    reports: [],
  }
  if s.states().is_empty() {
    s.phase = 1
  }
  s
}

///|
fn Session::item(self : Session) -> Map[String, Json] {
  guard self.contract.source is { "interactions": Array(items), .. } &&
    items[self.index] is Object(item) else {
    abort("compiled")
  }
  item
}

///|
fn Session::states(self : Session) -> Array[Json] {
  match self.item().get("providerStates") {
    Some(Array(a)) => a
    _ => []
  }
}

///|
fn state_info(state : Json) -> (String, Json) {
  guard state is Object(s) && s["name"] is String(name) else {
    abort("compiled")
  }
  let params = s.get("params").unwrap_or(Json::empty_object())
  // Actions cannot expose mutable JSON owned by the contract.
  let copy = parse_json(params.stringify()) catch { _ => abort("compiled") }
  (name, copy)
}

///|
pub fn Session::action(self : Session) -> Action {
  match self.phase {
    0 => {
      let (name, params) = state_info(self.states()[self.attempted])
      Setup(name, params)
    }
    1 => {
      let request = self.contract.requests[self.index]
      match request.post_body {
        Some(body) => PostJson(request.target, body)
        None => Send(request.target)
      }
    }
    2 => {
      let (name, params) = state_info(self.states()[self.remaining - 1])
      Cleanup(name, params)
    }
    _ => Done
  }
}

///|
fn Session::finish(self : Session) -> Unit {
  self.reports.push({
    "description": self.item()["description"],
    "mismatches": Json(self.mismatches),
    "errors": Json(self.errors),
  })
  self.index += 1
  if self.stop {
    while self.index < self.contract.count() {
      self.reports.push({
        "description": self.item()["description"],
        "mismatches": [],
        "errors": ["skipped because prior cleanup failed"],
      })
      self.index += 1
    }
  }
  if self.index == self.contract.count() {
    self.phase = 3
    return
  }
  self.attempted = 0
  self.remaining = 0
  self.mismatches = []
  self.errors = []
  self.phase = if self.states().is_empty() { 1 } else { 0 }
}

///|
fn Session::cleanup(self : Session) -> Unit {
  self.remaining = self.attempted
  if self.remaining == 0 {
    self.finish()
  } else {
    self.phase = 2
  }
}

///|
/// Failed setup is also cleaned: a hook may have partially changed provider data.
/// Cleanup runs in reverse order; cleanup failure aborts subsequent interactions.
pub fn Session::accept(
  self : Session,
  event : Event,
) -> Unit raise ContractError {
  match (self.phase, event) {
    (0 | 2, Ack | Failed(_)) | (1, Response(_, _, _) | Failed(_)) => ()
    _ =>
      raise Invalid(
        "event does not match pending action (or session already done)",
      )
  }
  if event is Failed(message) {
    let phase = match self.phase {
      0 => "setup"
      1 => "transport"
      _ => "cleanup"
    }
    self.errors.push(phase + ": " + message)
  }
  match self.phase {
    0 => {
      self.attempted += 1
      if event is Failed(_) {
        self.cleanup()
      } else if self.attempted == self.states().length() {
        self.phase = 1
      }
    }
    1 => {
      if event is Response(status, content_type, body) {
        self.mismatches = self.contract.match_response(
          self.index,
          status,
          content_type,
          body,
        ) catch {
          Invalid(message) => {
            self.errors.push("response: " + message)
            []
          }
        }
      }
      self.cleanup()
    }
    _ => {
      if event is Failed(_) {
        self.stop = true
      }
      self.remaining -= 1
      if self.remaining == 0 {
        self.finish()
      }
    }
  }
}

///|
/// A complete report is available only after all required cleanup attempts.
pub fn Session::report(self : Session) -> Json raise ContractError {
  if self.phase != 3 {
    raise Invalid("session has pending work")
  }
  parse_json(Json(self.reports).stringify())
}

///|
/// 0: passed; 1: mismatches; 2: execution/cleanup errors or incomplete work.
pub fn Session::exit_code(self : Session) -> Int32 {
  if self.phase != 3 {
    return 2
  }
  let mut mismatch = false
  for report in self.reports {
    guard report is { "errors": Array(errors), "mismatches": Array(diffs), .. } else {
      abort("report")
    }
    if !errors.is_empty() {
      return 2
    }
    if !diffs.is_empty() {
      mismatch = true
    }
  }
  if mismatch {
    1
  } else {
    0
  }
}
