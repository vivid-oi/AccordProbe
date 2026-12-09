///|
#cfg(target="native")
extern "C" fn exit_process(code : Int32) -> Unit = "exit"

///|
#cfg(target="wasm")
#unsafe_skip_stub_check
fn exit_process(code : Int32) -> Unit = "moonbitlang/async" "runtime/exit"

///|
async fn read_contract(path : String) -> @accordprobe.Contract {
  let file = @fs.open(path[:], mode=ReadOnly)
  defer file.close()
  let chunks = @buffer.Buffer()
  let mut size = 0
  while file.read_some(max_len=16384) is Some(chunk) {
    size += chunk.length()
    if size > 4000000 {
      fail("contract file exceeds 4 MB UTF-8")
    }
    chunks.write_bytes(chunk)
  }
  let text = @utf8.decode(chunks.to_bytes()) catch {
    _ => fail("contract file is not valid UTF-8")
  }
  @accordprobe.compile(text)
}

///|
async fn execute() -> Int32 {
  let args = @env.args()
  if args.get(1) == Some("--inspect") {
    if args.length() != 3 {
      fail("usage: probe --inspect PACT.json")
    }
    let contract = read_contract(args[2])
    @stdio.stdout.write(contract.summary().stringify() + "\n")
    return 0
  }
  if args.length() < 3 {
    fail(
      "usage: probe PACT.json PROVIDER_ORIGIN [STATE_URL] [--interaction DESCRIPTION ...] or probe --inspect PACT.json",
    )
  }
  let mut next = 3
  let state_url = match args.get(next) {
    Some(url) if !url.has_prefix("--") => {
      next += 1
      Some(url)
    }
    _ => None
  }
  let selected : Array[String] = []
  while next < args.length() {
    if args[next] != "--interaction" || next + 1 >= args.length() {
      fail("expected --interaction followed by an exact description")
    }
    selected.push(args[next + 1])
    next += 2
  }
  let full_contract = read_contract(args[1])
  let contract = if selected.is_empty() {
    full_contract
  } else {
    full_contract.select(selected[:])
  }
  let session = match state_url {
    Some(url) => @runner.verify(contract, args[2], state_url=url)
    None => @runner.verify(contract, args[2])
  }
  @stdio.stdout.write(session.report().stringify() + "\n")
  session.exit_code()
}

///|
async fn main {
  let code = execute() catch {
    @accordprobe.Invalid(message) => {
      @stdio.stderr.write(message + "\n")
      2
    }
    e => {
      @stdio.stderr.write(e.to_string() + "\n")
      2
    }
  }
  exit_process(code)
}
