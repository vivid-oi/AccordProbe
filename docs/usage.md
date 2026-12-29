# Using AccordProbe

AccordProbe verifies a restricted consumer-driven HTTP contract, not an OpenAPI
schema or a full Pact implementation. Run `compile` first: unsupported inputs
must be resolved explicitly, never stripped to obtain a passing report.

## Consumer changes an order view

The UI team supplies a V3 Pact with GET `/orders/7`, a literal `state` and a
scalar `$.id` type matcher, as in `examples/order.pact.json`. The API team adds
an `order exists` state hook that creates fixture order 7. CI runs the probe
against the test provider and hook URLs. An integer ID change passes its type
rule; returning a string or changing `state` fails with a JSON Pointer. Teardown
runs in both cases. The CLI exit code gates the build.

## Check a MoonBit handler without sockets

A downstream test loads and compiles its contract, obtains each owned
`interaction(index)`, invokes the handler using `request_target(index)`, then passes
its actual status, content type and serialized body to `match_response`.
Assert the mismatch array is empty. Use `Session` instead when the test must
coordinate multiple provider states: `Setup` calls local fixture code, `Send`
invokes a GET handler, `PostJson` passes the target and body to a POST handler,
and `Cleanup` reverses fixture changes. Report exceptions
as `Failed(message)` so cleanup is attempted. No HTTP dependency is needed.

## Investigate a CI regression locally

Check out the consumer's failing Pact file and start the provider with a local
test database. Run `cmd/probe` with the provider origin and state endpoint.
Inspect `mismatches` for status/body pointers and `errors` for setup, transport,
response decoding or cleanup failures. A setup failure skips the GET but still
tears down partially created state. A cleanup failure marks the run as an
execution error and skips remaining interactions. Fix the provider or fixture,
rerun, and require exit code 0. `examples/live` reproduces these paths offline
using a local loopback server and the same CLI.

For nested response fields, a rule such as `$.orders[0].id` selects only that
scalar. Sibling fields/array elements remain literal unless separately matched;
array length and order remain exact. Unsupported wildcard/composite rules reject
the whole contract. `moon test --target wasm --deny-warn` also runs the vendored
upstream examples, including `matches with type.json` with nested scalar rules.

## Search, filters and pagination

For a GET endpoint such as `/search`, supply `request.query` as
`{"q":["中文 +"],"tag":["a&b","second"],"empty":[""]}`. `request_target(0)`
returns `/search?empty=&q=%E4%B8%AD%E6%96%87%20%2B&tag=a%26b&tag=second`.
The HTTP adapter sends this same target, and the session exposes it via `Send`.
Use the target in local handler adapters too. Values are decoded strings, so an
input `%20` becomes `%2520`; it does not turn into a space. A path keeps its
existing escapes, and its spaces and non-ASCII text are encoded once. A stateless search contract needs no state URL:

```sh
moon run --target wasm cmd/probe -- examples/search.pact.json http://127.0.0.1:8080
```

The sample provider route and query bytes are checked by `examples/live`; the
production CLI takes arbitrary contracts that conform to the documented profile.
An empty query object emits no question mark. Use `{"key":[""]}` for `key=`;
`{"key":[]}` and null entries raise before any hook or provider request.

## Custom adapters

Use `PostJson(target, payload)` for the static JSON body declared by the
consumer. `examples/create-order.pact.json` exercises a create route with query
parameters, a content-type header and a structured body. The loopback test
asserts that the provider receives exactly one POST per run and that state is
cleaned on both pass and response mismatch. Run write interactions against a
test provider with disposable data and implement teardown for their effects.

`Session` is sequential and mutable; drive one pending action at a time. Call
`accept` exactly once per performed action. `Ack` is valid only for setup/cleanup;
`Response(status, content_type, body)` only for `Send` and `PostJson`.
`Failed` reports an execution error for any pending action.
An invalid event raises without changing the pending action. Cleanup completion
is required before `report()` can succeed. Do not infer success from an empty
partial report or an unexecuted compiled contract.

Reports contain descriptions, provider state names, mismatch paths/reasons and
execution error text. State parameters are omitted.
They omit full actual bodies. Reports can exceed the 1M-code-unit input limit
when a response has many mismatches. Consumers should read them with their usual
JSON parser. Matchers/format
extensions not listed in the README require the official Pact verifier today.

## Publish a CI test report

Run the verifier against your test provider. Save its JUnit output so the CI
runner can show one test case per interaction.

```sh
moon run --target wasm cmd/probe -- examples/order.pact.json http://127.0.0.1:8080 http://127.0.0.1:8080/state --format junit > accordprobe.xml
```

For GitLab CI, publish `accordprobe.xml` with `artifacts:reports:junit`. Retain
the verifier's exit code so an assertion failure still fails the job.
Completed verifications report assertion failures as `failure` and execution
errors as `error`. If an interaction has both, the error includes both sets
of details. The JSON report remains the default. Library users can call
`Session::junit()` after the session finishes.

CLI input errors before execution produce a stderr diagnostic and exit 2. XML
1.0 cannot represent certain characters. The XML report writes a visible
decimal code point marker for those characters, and JSON retains the original text.
Interactions sharing a description get their state names appended, then `#2`, `#3`
where only state parameters differ. In suite and testcase names, a literal `[XML character ` prefix is escaped
by writing its opening bracket as `[XML character 91]`. For example, U+0001
becomes `[XML character 1]`, while that literal text becomes
`[XML character 91]XML character 1]`. Decode these markers in one pass.
Filtering and reordering interactions preserve the encoded identities.
