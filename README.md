# AccordProbe

Embeddable consumer-driven contract checking for a deliberately bounded Pact V3
HTTP and asynchronous message profile. Apache-2.0. For teams maintaining both a consumer and its API.
This community implementation is not an official Pact integration or a claim of
full Pact compatibility. Upstream recommends Rust FFI for new implementations;
this project explores an independently usable portable MoonBit core.

## Supported scope

| Area | What works today |
| --- | --- |
| HTTP interactions | GET, HEAD, POST, PUT, PATCH, DELETE and OPTIONS with query, headers and provider states |
| Bodies | JSON, UTF-8 text (including YAML, JavaScript and CSV), XML, URL-encoded forms, multipart/form-data and declared binary types |
| Asynchronous messages | Contents and metadata through a callback or an HTTP message endpoint |
| Matching rules | Type, bounds, regex, equality, numeric, calendar, content type and dictionary values, combined with AND or OR |
| Generators | Random values, Uuid, Regex, Date/Time/DateTime, ProviderState and MockServerURL |
| Reports | JSON and JUnit, with exit codes 0, 1 and 2 |

All 226 request, response and message cases in the pinned Pact V3 suite return
the expected verdict, as listed in the [matrix](docs/matrix.md). CI also compares
120 generated HTTP interactions and 33 contract shapes written by other tools with
the official Pact Verifier. Limits for each area are described below. Unsupported input is rejected with an error.

Out of scope: Pact V4, Pact Broker and plugins. Equivalence with the reference
verifier has not been established for every regex dialect, scalar coercion,
generator and transport.

Planned follow-up work extends regex dialect and scalar coercion coverage and
tests more live transports. The [roadmap](docs/pact-v3-roadmap.md) records this
longer-term direction and its acceptance criteria.

## Install

Run `moon add vivid-oi/accordprobe@0.1.6` in a consumer module and import
`"vivid-oi/accordprobe"` in moon.pkg. The examples below use the 0.1.6 source checkout.

Use the compiler and matching core version in .github/workflows/verify.yml.

```sh
git clone https://github.com/vivid-oi/AccordProbe.git
cd AccordProbe
moon update
moon run --target wasm examples/live -- moon wasm
```

Expect exit 0 and “HTTP/CLI integration passed”. The loopback server uses an
ephemeral port.

## Quick start

### Check a response in a MoonBit test

Import the package for tests in `moon.pkg`:

```moonbit
import {
  "vivid-oi/accordprobe",
} for "test"
```

Then compile a contract and match a response. No HTTP server is involved.

```moonbit
///|
test "the order API still satisfies its consumer" {
  let pact =
    #|{
    #|  "consumer": { "name": "orders-ui" },
    #|  "provider": { "name": "orders-api" },
    #|  "metadata": { "pactSpecification": { "version": "3.0.0" } },
    #|  "interactions": [{
    #|    "description": "an existing order",
    #|    "request": { "method": "GET", "path": "/orders/7" },
    #|    "response": {
    #|      "status": 200,
    #|      "body": { "id": 7, "state": "paid" },
    #|      "matchingRules": {
    #|        "body": { "$.id": { "matchers": [{ "match": "type" }] } }
    #|      }
    #|    }
    #|  }]
    #|}
  let contract = @accordprobe.compile(pact)

  // The type rule accepts another integer ID.
  let passing = contract.match_response(
    0, 200, "application/json", "{\"id\":42,\"state\":\"paid\"}",
  )
  assert_eq(passing.length(), 0)

  // "state" has no rule, so its value must be equal.
  let failing = contract.match_response(
    0, 200, "application/json", "{\"id\":42,\"state\":\"cancelled\"}",
  )
  assert_eq(failing.map(m => m.path), ["/body/state"])
}
```

### Verify a running provider

```sh
moon run --target wasm cmd/probe -- --http examples/order.pact.json http://localhost:8080 --state http://localhost:8080/state
```

`--http` is the recommended mode for HTTP contracts. See
[HTTP verification](#http-verification) for its options and state hooks.

## Library workflow

`compile(text)` validates the entire contract before use. `Contract.count()` and
`interaction(index)` expose owned interaction descriptions to a test runner.
`match_response(index, status, content_type, body_text)` checks an actual response,
returning all observed mismatches with JSON Pointer paths. `encode()` retains
the supported input model for deterministic compile/encode/compile round trips.
`request_target(index)` returns the exact encoded target used by a session,
including the query string. Handler-based adapters should use this target rather
than reconstructing it from `request.path`.

```sh
moon update
moon test --target wasm --deny-warn
moon run --target wasm examples/demo
moon run --target wasm examples/live -- moon wasm
```

The portable example checks a provider response and demonstrates a broken field.
The on-disk `examples/order.pact.json` is an authored, standard-format test
contract, not a production capture. Tests can call the library around real
handler results without starting an HTTP server.

`Session::new(contract)` offers an I/O-independent sequential lifecycle: inspect
`action()`, perform `Setup`, `Send`, `PostJson` or `Cleanup`, then call
`accept(Ack | Response | Failed)`. Setup follows declaration order. Cleanup
reverses it, including a failed
setup that may have partially changed data. Invalid event kinds do not advance
the session. Response/transport errors still lead to cleanup. Cleanup failure
attempts the remaining cleanup and skips later interactions to avoid dirty state.
Only `Done` permits a complete `report()`; `exit_code()` returns 0 for success,
1 for mismatches, 2 for execution errors/incomplete work. Returned data is detached.

## HTTP verification

Use `--http` for HTTP contracts and `--messages` for asynchronous messages.

```sh
moon run --target wasm cmd/probe -- --http examples/order.pact.json http://localhost:8080 --state http://localhost:8080/state
moon run --target wasm cmd/probe -- --messages examples/paid-message.json http://localhost:8080/message --format junit
moon run --target wasm examples/live -- moon wasm
```

`--http` replays all methods and body types in the scope table, sends request
headers such as `Accept`, and applies request generators. Add `--state URL` when
the contract declares provider states. Both modes accept `--now` and `--format`
with json or junit. Exit 0 means success, 1 mismatch, 2 invalid input or
execution error.

The message endpoint receives a POST containing description and providerStates.
Return the raw message body, Content-Type and optional Pact-Message-Metadata
(standard Base64 of a JSON object). State parameters supply generator context.
Message generators run before the comparison. The official verifier compares with
the recorded example instead, so a generated field without a matching rule can get
a different verdict there.
The last command needs no provider. It runs a self-contained one with a passing,
failing and recovered message.

The state endpoint receives POST JSON
`{"state":"order exists","params":{"id":7},"action":"setup"}` and later
`action:"teardown"`. It must accept teardown after partially failed setup;
any non-2xx response fails the hook. Contracts with states require an explicit
hook URL before any network request. Stateless contracts need only the origin.
Hooks execute against disposable test data controlled by the provider owner.

With `--http`, a setup hook must return an empty body or a JSON object. The
object's keys feed the request generators of that interaction. Parameters
recorded in the contract supply the keys that no hook returns. If two states
record the same key, the later one applies.

HTTP(S) origins have no path prefix, credentials, query or fragment; state
and message URLs may include a path. No redirects/retries/authentication are added. Each exchange
has a 5-second deadline and a 1 MB response-body limit, including hooks. Input
files are bounded to 4 MB and strictly decoded as UTF-8 before contract validation.
HTTP headers are handled by `moonbitlang/async`; TLS uses its default trust roots.
Current integration tests exercise loopback HTTP, not external TLS servers.
Process termination/cancellation cannot guarantee external-state cleanup.

### Strict positional mode

`probe PACT.json ORIGIN [STATE_URL]` applies the stricter
[implemented profile](#implemented-profile): GET and JSON POST only, and no
request headers other than a JSON POST's Content-Type. It is also the mode that
supports `--interaction` and `--format explain`.

Use the offline inspection command to check a contract before starting the
provider. It applies the same input limits and compiler as verification. The
JSON summary identifies the two parties and lists each interaction's method,
path, expected status, body assertion and state names. Request and response
bodies, query values and state parameters are omitted. Scripts using the
library can get the same JSON with `Contract::summary()`.

```sh
moon run --target wasm cmd/probe -- --inspect examples/create-order.pact.json
```

Inspection exits with 0 on success or 2 for invalid input. Contract validation
uses zero-based JSON Pointer paths such as `/interactions/2/response/status`.
Indices refer to the full input before selection. Syntax errors use parser
locations and nesting errors include the zero-based UTF-16 offset.

To reproduce a failure in a contract with several interactions, pass
`--interaction DESCRIPTION` after the provider origin and any state URL.
Descriptions are exact and case sensitive. A description shared by several
provider states selects all of them. Repeat the flag to select several
interactions. The verifier compiles the entire Pact first and runs the selected
interactions in their original order. Unknown or repeated descriptions exit
with 2 before any request. The report and state setup cover only the selection.
`Contract::select()` provides the same behavior for library callers.

```sh
moon run --target wasm cmd/probe -- examples/create-order.pact.json http://127.0.0.1:8080 http://127.0.0.1:8080/state --interaction "create order in a disposable fixture"
```

The `vivid-oi/accordprobe/http` package exposes async `verify(contract, origin,
state_url?)` on Wasm and Native. The CLI reads a user-supplied Pact file and
prints JSON to stdout by default. Diagnostics go to stderr. Its process exit codes
have the same 0/1/2 meanings. To run the strict mode against a provider:

```sh
moon update
moon run --target wasm cmd/probe -- examples/order.pact.json http://127.0.0.1:8080 http://127.0.0.1:8080/state
```

Pass `--format junit` to produce a JUnit XML report for CI. The same verification
exit codes apply. See [report integration](docs/usage.md#publish-a-ci-test-report).

The create-order example sends a POST with a structured JSON body to a test
provider. `PostJson(target, payload)` supplies the encoded target and serialized
body. Custom session adapters should handle this action by sending UTF-8
`application/json`. `Send(target)` is still the GET action.

```sh
moon run --target wasm cmd/probe -- examples/create-order.pact.json http://127.0.0.1:8080 http://127.0.0.1:8080/state
```

`examples/live` starts a loopback server on an OS-assigned port and runs the real
CLI as a child process against `examples/order.pact.json`. It checks passing and
broken responses, malformed/oversized/invalid UTF-8 bodies, setup/cleanup failure,
invalid files, state cleanup, and an actual search request with Unicode/repeated
query parameters from `examples/search.pact.json`. It also verifies a status-only
204 and a POST request with provider state setup and cleanup. See
[usage scenarios](docs/usage.md) for downstream integration.

## Implemented profile

These limits apply to `compile`, `Session` and the strict positional CLI. The
`--http` and `--messages` modes accept the wider scope listed at the top.

- Specification version exactly 3.0.0, with 1..256 GET or POST interactions.
- POST requires a JSON object or array. The verifier sends it with
  `Content-Type: application/json`. The Pact may omit that header or specify it as
  a string or a single-element string array. Field names and the bare JSON
  media type are case insensitive. Duplicate names differing only in case
  and request media type parameters are rejected. Other request headers, scalar POST
  bodies and GET bodies are outside the profile.
- Origin-relative paths without query, fragment, backslash or controls. Spaces,
  non-ASCII text and characters that a URL cannot hold are percent-encoded as
  UTF-8. Existing escapes such as `%2F` stay as written.
- Optional V3 `request.query` objects map names to nonempty arrays of strings.
  UTF-8 query names/values are percent-encoded once (`%20` for spaces, `%2B` for
  plus); empty strings and repeated values are retained. Keys sort lexically,
  values retain declaration order. At most 256 pairs and an 8192-code-unit full
  target. Put query data in `query`, never in `path`.
  String-form queries, bare/null values, empty value arrays and query matchers
  are refused rather than coerced or dropped.
- Status 100..599 and an optional `Content-Type` response header declared as
  a string or one-element string array. The supported media type is
  `application/json` with optional `charset=utf-8`. Header names, media type
  and charset values are case insensitive. Match the spelling of the charset parameter name exactly. The verifier accepts quoted UTF-8 and
  surrounding HTTP whitespace. An explicit charset must appear in the
  response. A bare JSON expectation also accepts a UTF-8 parameter. Without a
  declared header a JSON object, array, number or boolean still requires a JSON
  media type if the response names one. Duplicate
  values and unsupported parameters are rejected in the contract and reported
  as mismatches in the response.
- Omitting `response.body` makes verification status/header-only, as used by
  [the 204 readiness example](examples/no-content.pact.json). A present body is
  a JSON value. An example of `null` or `""` expects a response without body
  bytes, as in the official verifier. For any other example zero received bytes
  are a `/body` mismatch. Body rules require an example body.
  HTTP size and UTF-8 checks apply to all responses.
- Literal matching: object expected members are required and extra members are
  allowed, so an empty example accepts any object. An `equality` rule compares
  the whole value, rejects extra members and overrides rules below it;
  a direct `values` matcher on a dictionary instead checks the actual entries.
  Shared keys use their own examples. New keys use the lexically first example.
  Pair with `$.*` and `type` to accept changing keys with typed values.
  Literal arrays retain exact length and order. Rules use quoted or dotted keys,
  indices, `.*` and `[*]`. Exact segments score twice a wildcard. Ties
  favor the longer path then declaration order. Groups support AND and OR.
  Type rules cascade into nested objects and repeat examples for longer arrays.
  A field path on an array root selects nothing, so write `$[*].id` instead of `$.id`.
  A direct field wildcard checks extra keys against the lexically first example field.
  Bounds apply at the declared level. A comparison visits at most 100,000 nodes.
- `integer`, `decimal` and `number` body rules distinguish JSON
  integers, fractional or exponent tokens, and either numeric form. Numeric
  literals compare exact decimal values within the same token kind. Original
  tokens survive contract encoding, POST serialization, and state parameters.
  In headers, queries, forms, XML attributes and XML `#text` these rules read the
  text, so an `integer` rule on `X-Total` accepts `40`. Integer text is unsigned.
  JSON input allows 1M UTF-16 code units and at most 32 nested objects or
  arrays, counting the root container and empty containers. The same limit
  covers opaque metadata and extra fields in parsed responses. Duplicate decoded keys
  are rejected. Integers compare digit by digit at any length and reject `-0`.
  Pact Verifier reads integers beyond 64 bits as floating point, so its verdict
  can differ there. Numbers have a 128-character token limit and explicit
  exponents are bounded to ±128. HTTP status and array bounds require integer
  tokens.
- A regex must match the whole scalar text, as in the official verifier. Use
  `.*` around a pattern to look inside a value. A number is matched as written
  in the JSON. Dot excludes LF.
  Unicode shorthand classes, properties (`\p{L}`, `\P{L}`), boundaries, case folding, anchors and counted
  groups are supported. Matching also supports lookahead, fixed-width lookbehind, numeric capture references and leading (?s) or (?m). See scalar_rules_test.mbt for examples. Generation uses a smaller grammar.
  Patterns allow 512 code units and inputs 65,536.
- Calendar rules support date, time, datetime and timestamp with numeric and English
  Java formats such as `yyyy-MM-dd'T'HH:mm:ssXXX`. Years 0001–9999,
  leap days, offsets through ±18:00 and complete input consumption are checked.
  The format may be stored under `format` or under the matcher's own name, as in
  `{"match":"date","date":"yyyy-MM-dd"}`.
  Two-digit years refer to 2000–2099. Unsupported tokens fail compilation.
- Up to 16 provider states per interaction, with object parameters. Compilation
  alone does not execute hooks or prove provider behavior. All unknown semantic
  fields reject input. Metadata is retained as opaque JSON under the same budgets.
  Contracts downloaded from a Pact Broker load unchanged: `_id`, `_links` and
  `createdAt` are ignored, and so are empty rule or generator categories such as
  `"status": {}`. `--http`, `--messages` and `prepare_exchange` treat an optional
  field recorded as `null`, such as `"params": null`, as absent.
- One description may cover several interactions when their provider states or
  state parameters differ. Repeating both is an error. JSON reports list the
  state names of each interaction in `provider_states`. JUnit adds them to a
  shared description, as in `get user (given user exists)`.
- Response `generators` are accepted and not executed. They feed the consumer's
  mock server, so the provider is compared with the recorded example.

The original positional CLI excludes request generators, request rules, Broker, messages,
plugins, XML and forms. Use `--http`, `--messages` or the library APIs below
for the supported ones. Unsupported live input raises
`ContractError`; it is never treated as a passing check. Invalid actual JSON
also raises instead of yielding an empty mismatch report. Source plans are
immutable and returned JSON is detached. No performance advantage is claimed.

## Engineering

Verified toolchain: compiler/core 1.0.0-rc3+59b6157b9, used by every CI job.
The module uses the `moon.mod` and `moon.pkg` formats. Pure core targets Wasm,
Wasm-GC, JavaScript and Native.
Run `moon fmt --check`, `moon info`, `moon check --target all --deny-warn` and
tests on each target; native execution requires a C compiler.

CI runs portable tests/examples and actual Native tests, including live HTTP/CLI,
on Linux, macOS and Windows. The async adapter/CLI is intentionally excluded from
Wasm-GC and JavaScript; the pure contract/session core supports both.

## V3 library workflows

- `match_binary(expected, actual)` accepts raw Bytes (up to 1M each). Literal
  differences report the first differing byte or length. For example,
  `match_binary(b"", data, content_type="image/png")` checks the actual
  signature independently of the declared header. See [binary tests](binary_test.mbt).
- `match_part` expects canonical padded standard Base64 for HTTP body or
  message contents declared as octet-stream, PDF, ZIP, gzip, WebAssembly,
  binary image, audio, video or font. Declare the type in Content-Type or
  message metadata contentType. Root equality and contentType rules may
  combine with AND or OR. Signature checks recognize PNG, JPEG, GIF, WebP,
  WAV, PDF, ZIP, gzip and Wasm v1. They do not validate complete files.
  Octet-stream accepts arbitrary bytes. Unsupported signatures are errors.
  Use --http for binary replay. Contract files themselves are UTF-8 JSON.

- `match_part(Request | ResponsePart | Message, expected, actual)` compares
  JSON-encoded Pact fragments. For multi-value header/query rules use
  `tag[*]` and `tag[1]` in the category alongside a type rule with bounds.
  Repeated queries preserve order. A rule on Accept, Accept-Encoding,
  Accept-Language, Allow, Cache-Control, If-Match, If-None-Match, Vary or an
  Access-Control list header applies to each item. A rule on another header sees
  its whole text. Without a rule, spacing around commas does not matter except in
  dates and cookies.
  Common list headers (Accept, Link, Via, Vary and others) split outside
  quotes, comments and Link URIs. Set-Cookie remains separate. Media parameters
  ignore order and charset case while retaining case-sensitive boundary values. Requests check extra fields strictly.
  XML uses expanded names, attributes
  and ordered same-name siblings. A type rule on an element or its parent accepts
  another number of items, at least one, and checks each of them. XML paths carry no
  positions: a rule on `$.shelf.book[*]` or `$.shelf.book[0]` selects nothing and the
  example is compared as written. Use `$.shelf.book`. Direct text nodes are trimmed individually then joined at `#text`. Mixed content keeps children separate from direct text. Text and attribute matchers support AND and OR. DTDs are rejected.
- A message `contentType` or `content-type` in the metadata compares like the HTTP
  header. A provider may add `; charset=utf-8` to an example without it.
- `prepare_exchange` and `--http` read a body without a declared `Content-Type` by
  its shape: XML, HTML, JSON or otherwise plain text. The response must have that
  type if it names one. Undeclared text, HTML and XML requests are sent as
  written without a `Content-Type`. JSON requests get `application/json`.
- `Generation::new(Provider, seed, now=utc, context=json)` creates a stream
  with a 32-byte seed. Call `stream.generate(Request, part)` to materialize
  a fresh part. Supports body paths, headers, query, path, status and message
  metadata by part kind. ProviderState uses provider context and MockServerURL
  uses consumer context. Other generators include RandomInt, RandomDecimal,
  RandomHexadecimal, RandomString, RandomBoolean, Uuid, Regex and zoned
  Date/Time/DateTime. See [examples and boundaries](generators_test.mbt).
  The clock takes ISO seconds with optional milliseconds and Z or a fixed offset.
  Date formats support yyyy, yy, M to MMMM, d and dd, E to EEEE, H/HH, h/hh with a, m/mm, s/ss, one to nine S characters (millisecond clock, padded zeros), X to XXX,
  Z and quoted literals. Expressions accept now, today, yesterday, tomorrow, noon, midnight, next/last (e.g. `next Thursday`, `last month`, `next fortnight`) and signed adjustments from years through milliseconds. `today + 1 month - 2 days` clamps month ends then subtracts days. Append a zone as in `2024-03-09T12:00:00-05:00[America/New_York]`. A calendar day preserves noon, while 24 hours reaches 13:00 across this transition. Gaps and conflicting offsets fail. Folds retain a valid prior offset. Output includes the offset, not the zone label. Regex generation supports Unicode properties, numbered captures and assertion checks. A bounded alphabet and 16 attempts limit synthesis. Each candidate must fully match the original pattern. No verified sample produces an explicit error, even for some satisfiable patterns.
- Body generators accept both `rows[0].id` and `$.rows[0].id`. An implicit
  root requires an ASCII letter or digit at the start of the path. Two paths
  resolving to the same sequence of field and index steps are rejected.
- `verify_messages(source, handler, generation~)` preflights all messages.
  Supply a generation stream only for generated contracts. Prepare and
  Release receive a state name and parameters. Produce receives the description
  and returns a JSON envelope with contents and metadata. Release runs in
  reverse order on errors. Run the consumer-generated notification example
  with `npm ci --prefix examples/pact-js` then
  `moon run --target wasm examples/interoperability`.

The [matrix](docs/matrix.md) checks all 226 pinned fragments. To reproduce,
check out pact-foundation/pact-specification at
`c1aba5c7a168690e6742eff800e38f9aa1e74c3a` in a sibling folder called pact-specification and run
`moon run --target wasm examples/matrix -- ../pact-specification/testcases docs/matrix.md`.
The [18 embedded cases](fixtures/pact-v3/README.md) also run offline.

The [interoperability suite](examples/interoperability/README.md) verifies an
unaltered Pact JS V3 contract against a live MoonBit provider, checks a deliberate
regression, and compares matched and mismatched cases with a pinned official
Pact Verifier in CI. Both runners must reject a changed charset parameter name.

## Run the official engine explicitly

Use this opt-in mode for reference semantics, including provider interactions outside the embedded implementation. It runs the installed Pact Verifier v1.5.2 via Node. It never retries a failed embedded run. Only use trusted contracts and test providers. A verification can change provider state.

```sh
npm ci --prefix examples/pact-js
moon run --target wasm examples/interoperability
moon run --target wasm cmd/probe -- --reference examples/paid-message.json 127.0.0.1 8080 --base /message --state http://127.0.0.1:8080/state
```

The first run starts a loopback fixture and checks HTTP and message contracts including failure and recovery. The second requires your provider. Use a DNS hostname or IPv4 address and port 1–65535. Add `--https` for TLS. Override the default Node CLI script with `ACCORDPROBE_PACT_CLI`. The CLI takes one V3.0.0 document with interactions or messages. It preflights input under the JSON limits above, passes an unchanged snapshot to the verifier and checks the report against the submitted descriptions, counts, result and exit code. A fresh temporary directory is removed after use. The summary includes descriptions and engine identity. It omits payloads. Exit codes are 0 for success, 1 for mismatches and 2 for invalid input, engine errors or inconsistent reports. Embedded generation, selection and JUnit options do not apply to this mode.

Sources and precise licensing are recorded in [SOURCES.md](SOURCES.md).

## Extended provider transport

Call `prepare_exchange(request_json, response_json)` then `@runner.replay(origin, plan)` with the http package on Wasm or Native. Supports GET, HEAD, POST, PUT, PATCH, DELETE and OPTIONS, JSON, UTF-8 text/XML, forms and declared binary bodies. Common list headers are combined. Transport-managed and unsafe repeated request fields fail before dispatch. Response headers use the async client's normalized map. The `--http` CLI mode uses this transport. See examples/live for a PATCH loopback test.

`@runner.provider(source, origin, state_url=url, now=clock)` replays a V3 HTTP document. Each setup hook may return an empty body or a JSON object. Keys feed request generators for one interaction only. Conflicts stop dispatch, cleanup runs in reverse and a cleanup failure blocks subsequent sends. Use a fixed ISO clock for temporal generation. Static examples are checked before setup. Dynamic generator validity is checked after setup and before dispatch. `Verification` exposes code, report() and junit().

### URL-encoded forms

An `application/x-www-form-urlencoded` body is a string in the contract, e.g. `"user=a+b&next=%2Fhome"`. Requests send it unchanged. Comparison decodes both sides, so field order and equivalent escapes do not matter. Missing and additional fields are mismatches, and repeated values keep their order.

Match a field with `$.user` or `$['tags[]']` and one repeated value with `$.tag[1]` or `$.tag[*]`. A rule other than equality on the field itself also accepts another number of values, within `min` and `max` when given. Values are text: `integer` accepts unsigned digits, `decimal` and `number` any decimal spelling. A request generator such as `$.user` replaces the first value of that field. See form_body_test.mbt.

### Multipart forms

`form_data(content_type, bytes)` returns arrays by field name in occurrence order. `--http` and `match_part` accept multipart/form-data as CRLF text beginning with -- or padded Base64. Match `$.tag[0].value` or `$.photo[0].attributes.filename`. Files use Base64 values. The header boundary is compared literally. Limits are 1 MB, 256 parts, 8192 header bytes per part and a 70-character boundary. Nested multipart/mixed and form-data share the part limit across eight levels including the root. Attachments inherit an omitted field name. Nested values follow the same projection, e.g. `$.files[0].value.files[0].value`. The empty attribute key records non-form dispositions. Preambles, epilogues and transfer encodings are rejected. See multipart_test.mbt.

## Rule lookup

Compiled contracts retain a trie with distinct field, index and wildcard edges. Lookup ranks matching prefixes by exact segment count, depth and declaration order. Run `moon bench --target wasm` for a lookup-only comparison on 252 rules. The regression suite compares 8,450 concrete paths against the linear selector.

### Diagnostic reports

For the original session CLI use `--format explain` or call `Session::explain(limit=100)`. The JSON includes interaction indices, mismatch codes, JSON pointers, direct/inherited rule paths, weights and aggregate counts. It excludes values, descriptions and arbitrary transport errors. Field names are visible. Limit 1–1000 affects details only. Standard JSON and JUnit preserve their previous behavior and may contain untrusted error text.

### Preserving repeated fields

For transports that expose individual lines, use `prepare_lines(request_json, response_json)`.
Send the verb, target and optional payload with every pair in `plan.lines`.
Pass status, response pairs and bytes to `plan.check`. Names compare case insensitively.
Order within a field matters. See [the Set-Cookie example](lines_test.mbt).
The bundled client cannot reconstruct physical lines from its normalized map.

CBOR and protobuf use opaque Base64 equality. Zstandard, XZ, FLAC and WOFF/WOFF2
also support prefix recognition. Signature matches do not validate file contents.
