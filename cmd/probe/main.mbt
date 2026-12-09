///|
#cfg(target="native")
extern "C" fn exit_process(code : Int32) -> Unit = "exit"

///|
#cfg(target="wasm")
#unsafe_skip_stub_check
fn exit_process(code : Int32) -> Unit = "moonbitlang/async" "runtime/exit"

///|
async fn execute() -> Int32 {
  let args = @env.args()
  if args.length() < 3 || args.length() > 4 {
    fail("usage: probe PACT.json PROVIDER_ORIGIN [STATE_URL]")
  }
  let file = @fs.open(args[1][:], mode=ReadOnly)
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
  let contract = @accordprobe.compile(text)
  let session = if args.length() == 4 {
    @runner.verify(contract, args[2], state_url=args[3])
  } else {
    @runner.verify(contract, args[2])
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
