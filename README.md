# AccordProbe

Embeddable consumer-driven contract checking for a deliberately bounded Pact V3
HTTP/JSON profile. Apache-2.0. For teams maintaining both a consumer and its API.
This community implementation is not an official Pact integration or a claim of
full Pact compatibility. Upstream recommends Rust FFI for new implementations;
this project explores an independently usable portable MoonBit core.

## Library workflow

`compile(text)` validates the entire contract before use. `Contract.count()` and
`interaction(index)` expose owned interaction descriptions to a test runner.
`match_response(index, status, content_type, body_text)` checks an actual response,
returning all observed mismatches with JSON Pointer paths. `encode()` retains
the supported input model for deterministic compile/encode/compile round trips.

```sh
moon test --target wasm --deny-warn
moon run --target wasm examples/demo
```

The portable example checks a provider response and demonstrates a broken field.
The on-disk `examples/order.pact.json` is an authored, standard-format test
contract, not a production capture. Tests can call the library around real
handler results without starting an HTTP server.

## Implemented profile

- Specification version exactly 3.0.0; 1..256 uniquely described GET interactions.
- Origin-relative paths without query, fragment, backslash or control characters.
- Required JSON response body, status 100..599 and optional application/json header.
- Literal matching: object expected members are required, extra members allowed
  for nonempty expected objects; an empty example requires an empty actual object;
  arrays retain exact length/order; values must match. Type rules support only
  direct `$.field` scalar examples (string, boolean, bounded integer), one rule,
  AND combination. Composite type rules and wildcard/nested paths are refused.
- JSON input at most 1M UTF-16 code units, nesting 32; duplicate decoded keys
  refused. Only integer numeric tokens of up to 15 digits are accepted, so
  conversion cannot round decimals, exponent notation or large integers silently.
  Unsupported numeric syntax is refused even in opaque metadata/state parameters.
- Provider state names/parameters are retained for caller execution; compilation
  alone does not set state or prove provider behavior. All unknown semantic
  fields reject input. Metadata is retained as opaque JSON under the same budgets.

No regex, decimal matching, generators, request headers/body/query, Broker,
messages, plugins, XML or multipart support. Unsupported input raises
`ContractError`; it is never treated as a passing check. Invalid actual JSON
also raises instead of yielding an empty mismatch report. Source plans are
immutable and returned JSON is detached. No performance advantage is claimed.

## Engineering

Verified toolchain: compiler/core 0.10.19+bee578715, recognized `moon.mod` and
`moon.pkg` format. Pure core targets Wasm, Wasm-GC, JavaScript and Native.
Run `moon fmt --check`, `moon info`, `moon check --target all --deny-warn` and
tests on each target; native execution requires a C compiler.

Next complete capability: provider-state lifecycle and an HTTP verification CLI,
followed by reference-engine differential coverage before expanding matcher scope.
For full Pact interoperability today, use the official Pact verifier.

Sources and precise licensing are recorded in [SOURCES.md](SOURCES.md).
