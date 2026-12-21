///|
#cfg(target="native")
extern "C" fn exit_process(code : Int32) -> Unit = "exit"

///|
#cfg(target="wasm")
#unsafe_skip_stub_check
fn exit_process(code : Int32) -> Unit = "moonbitlang/async" "runtime/exit"

///|
async fn read_source(path : String) -> String {
  let file = @fs.open(path[:], mode=ReadOnly)
  defer file.close()
  let chunks = @buffer.Buffer()
  let mut size = 0
  while file.read_some(max_len=16384) is Some(chunk) {
    size += chunk.length()
    if size > 4000000 {
      fail("contract file exceeds 4 MB UTF-8")
    }
    chunks.write_bytesview(chunk)
  }
  let text = @utf8.decode(chunks.to_bytes()) catch {
    _ => fail("contract file is not valid UTF-8")
  }
  text
}

///|
async fn read_contract(path : String) -> @accordprobe.Contract {
  @accordprobe.compile(read_source(path))
}

///|
async fn execute() -> Int32 {
  let args = @env.args()
  let usage = "usage: probe --reference PACT.json HOST PORT [--state URL] [--base PATH] [--https]\n       probe PACT.json PROVIDER_ORIGIN [STATE_URL] [--interaction DESCRIPTION ...] [--format json|junit|explain]\n       probe --inspect PACT.json\n       probe --http|--messages PACT.json URL [--state URL] [--now CLOCK] [--format json|junit]"
  if args.length() == 2 && args[1] == "--help" {
    @stdio.stdout.write(usage + "\n")
    return 0
  }
  if args.get(1) == Some("--reference") {
    return reference(args)
  }
  if args.get(1) is Some("--http" | "--messages") {
    guard args.length() >= 4 else { fail(usage) }
    let opts : Map[String, String] = Map([])
    let mut i = 4
    while i < args.length() {
      let k = args[i]
      guard ["--format", "--now", "--state"].contains(k) &&
        !opts.contains(k) &&
        args.get(i + 1) is Some(v) else {
        fail(usage)
      }
      opts[k] = v
      i += 2
    }
    let now = opts.get("--now").unwrap_or("")
    let format = opts.get("--format").unwrap_or("json")
    guard format == "json" || format == "junit" else { fail(usage) }
    let source = read_source(args[2])
    let result = if args[1] == "--messages" {
      guard !opts.contains("--state") else {
        fail("message endpoint receives providerStates directly")
      }
      @runner.messages(source, args[3], now~)
    } else {
      @runner.provider(source, args[3], state_url?=opts.get("--state"), now~)
    }
    @stdio.stdout.write(
      if format == "junit" {
        result.junit()
      } else {
        result.report().stringify() + "\n"
      },
    )
    return result.code
  }
  if args.get(1) == Some("--inspect") {
    if args.length() != 3 {
      fail("usage: probe --inspect PACT.json")
    }
    let contract = read_contract(args[2])
    @stdio.stdout.write(contract.summary().stringify() + "\n")
    return 0
  }
  if args.length() < 3 {
    fail(usage)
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
  let mut format = None
  while next < args.length() {
    let flag = args[next]
    guard args.get(next + 1) is Some(value) else {
      fail("missing value for " + flag)
    }
    match flag {
      "--interaction" => selected.push(value)
      "--format" => {
        if format is Some(_) {
          fail("--format may be specified once")
        }
        if value != "json" && value != "junit" && value != "explain" {
          fail("--format must be json, junit or explain")
        }
        format = Some(value)
      }
      _ => fail("unknown option: " + flag)
    }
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
  let report = if format == Some("junit") {
    session.junit()
  } else if format == Some("explain") {
    session.explain().stringify() + "\n"
  } else {
    session.report().stringify() + "\n"
  }
  @stdio.stdout.write(report)
  session.exit_code()
}

///|
async fn main {
  let code = execute() catch {
    e => {
      let diagnostic = match e {
        @accordprobe.Invalid(message) => message
        _ => e.to_string()
      }
      @async.protect_from_cancel(async fn() {
        @stdio.stderr.write(diagnostic + "\n")
      })
      2
    }
  }
  exit_process(code)
}
