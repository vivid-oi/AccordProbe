# Sources and licenses

- The implicit generator root regression follows the [Pact Rust V3 message
  fixture](https://github.com/pact-foundation/pact-reference/blob/30dca219b8a4b673965a50b48909506fb8c6d9e2/rust/pact_matching/tests/v3-message-pact-generators.json)
  and [path parser](https://github.com/pact-foundation/pact-reference/blob/30dca219b8a4b673965a50b48909506fb8c6d9e2/rust/pact_models/src/path_exp.rs)
  (MIT). The tests use synthetic message fragments and check alias conflicts.

- Implementation and synthetic test contracts are authored for this project,
  Apache-2.0. No production adoption or production capture is claimed.
- Earlier versions of `json.mbt` adapted the duplicate-key scanner from MetricStitch commit
  `245578ebca3f739add2bc87266150c64390fcd2c`, Apache-2.0.
  https://github.com/vivid-oi/MetricStitch/blob/245578ebca3f739add2bc87266150c64390fcd2c/json_input.mbt
  Root LICENSE reuses that project's standard Apache-2.0 license text.
- JSON token preservation and duplicate-key rejection use MoonBit core JSON.
  String regex matching uses the MoonBit core regex engine (Apache-2.0).
  AccordProbe's decimal normalization and regex profile adapter are authored here.
  [MoonBit regex documentation](https://github.com/moonbitlang/lexmatch_spec)
  · [Pact matching guide](https://docs.pact.io/implementation_guides/rust/pact_matching#supported-matchers)
- Pact V3 format and response matching are behavioral references. No reference
  implementation code is copied.
  https://github.com/pact-foundation/pact-specification (MIT)
  https://docs.pact.io/implementation_guides/rust/pact_matching
- Eighteen Pact V3 response JSON vectors are vendored under
  `fixtures/pact-v3` from commit `c1aba5c7a168690e6742eff800e38f9aa1e74c3a`.
  All are matched against the original expected outcomes. Generated `vectors_test.mbt` embeds
  the same data with normalized line endings for portable tests. The MIT notice
  from repository master `2746817263962c3c470e2f16157153eb78c299bd` is retained
  alongside the files; see that directory's README for exact links and adapter
  details. This selected suite does not establish full conformance.
- The interoperability example uses [Pact JS](https://github.com/pact-foundation/pact-js)
  16.0.4 and the official [Pact CLI](https://github.com/pact-foundation/pact-cli)
  npm package 19.0.1 (both MIT). The CLI is also an optional runtime dependency for --reference. The MoonBit provider,
  consumer example and differential cases are authored for this project.
  See [the example](examples/interoperability/README.md) for exact version
  and comparison scope.
- URL-encoded form parsing and escaping follow the
  [WHATWG URL Standard](https://url.spec.whatwg.org/#application/x-www-form-urlencoded).
  Field rules were checked against the behavior of Pact Verifier v1.5.2. No code
  is copied.
- HTTP, timeout, filesystem and subprocess I/O use `moonbitlang/async` 0.22.11,
  Apache-2.0: https://github.com/moonbitlang/async . This dependency is not vendored.
  The CLI's target-specific process exit binding follows the existing
  MetricStitch CLI pattern (same source repository/license noted above).
- Query serialization follows the V3 object-of-string-arrays format and RFC 3986
  UTF-8 percent encoding. No external encoder implementation is copied.
  https://github.com/pact-foundation/pact-specification/tree/c1aba5c7a168690e6742eff800e38f9aa1e74c3a/testcases/request/query
  https://www.rfc-editor.org/rfc/rfc3986#section-2.1
  `examples/search.pact.json` is authored synthetic data, Apache-2.0.
- `examples/no-content.pact.json` is authored synthetic data, Apache-2.0.
- JUnit report structure follows [GitLab's documented JUnit subset](https://docs.gitlab.com/ci/testing/unit_test_reports/#junit-xml-format-specification)
  and the [XML 1.0 character rules](https://www.w3.org/TR/xml/#charsets).
  No external formatter or test implementation is copied.
- `examples/order-list.pact.json` is authored synthetic data, Apache-2.0.
  Array type and length bounds follow the [Pact matching guide](https://docs.pact.io/implementation_guides/rust/pact_matching#supported-matchers).
- `examples/create-order.pact.json` is authored synthetic data, Apache-2.0.
  Its POST method, body and header shape follow the [Pact V3 schema](https://github.com/pactflow/pact-schemas/blob/main/dist/pact-schema-v3.json).
- The full [MIT V3 corpus](https://github.com/pact-foundation/pact-specification/tree/c1aba5c7a168690e6742eff800e38f9aa1e74c3a/testcases)
  is checked out separately in CI. The matrix records names and outcomes.
- [Milky2018/xml 0.6.1](https://github.com/moonbit-community/xml-mbt)
  (Apache-2.0) supplies namespace events. MoonBit core random supplies ChaCha8.
  Generator behavior references [Pact models](https://github.com/pact-foundation/pact-reference/tree/master/rust/pact_models/src/generators)
  (MIT). No reference implementation code was imported.
- [moonregex](https://github.com/moonbitstack/moonregex) 0.4.0 and moonucd 0.4.0 (Apache-2.0) provide Unicode rule matching with a one-million step limit. Core regex still checks generator samples and structural budgets.
- Binary envelopes use MoonBit core encoding/base64 and utf8 (Apache-2.0).
  [RFC 4648](https://www.rfc-editor.org/rfc/rfc4648) describes canonical
  Base64. Calendar and signature tests use synthetic byte prefixes and dates.
  The tests and calendar arithmetic are local implementations. Pact V3
  contentType behavior follows the [matching guide](https://docs.pact.io/implementation_guides/rust/pact_matching).
- Extended HTTP and message fixtures, generated pairs, lookup benchmark, property checks and form payloads are synthetic project tests (Apache-2.0). Message transport follows [Pact provider verification](https://docs.pact.io/implementation_guides/rust/pact_verifier). Multipart parsing follows [RFC 7578](https://www.rfc-editor.org/rfc/rfc7578) within the documented limits. No external transport code was copied.
- [walkzzz/chrono_tz-mbt 0.1.9](https://github.com/walkzzz/chrono_tz-mbt)
  and [caijiewei295/tzif-engine 0.1.0](https://mooncakes.io/docs/caijiewei295/tzif-engine)
  (Apache-2.0) provide IANA time zone data access and transition resolution.
  The clock, nested upload, header and regex regression inputs are synthetic project tests.
- The two dictionary comparisons use the rule layout of the
  [Pact V3 values fixture](https://github.com/pact-foundation/pact-reference/blob/30dca219b8a4b673965a50b48909506fb8c6d9e2/compatibility-suite/pact-compatibility-suite/fixtures/values-matcher-v3.json)
  and the [reference map comparison](https://github.com/pact-foundation/pact-reference/blob/30dca219b8a4b673965a50b48909506fb8c6d9e2/rust/pact_matching/src/matchingrules.rs)
  as behavioral references (MIT). Payloads and MoonBit implementation are local.
- [Pact XML comparison](https://github.com/pact-foundation/pact-reference/blob/30dca219b8a4b673965a50b48909506fb8c6d9e2/rust/pact_matching/src/xml.rs)
  and [date expression grammar](https://github.com/pact-foundation/pact-reference/blob/30dca219b8a4b673965a50b48909506fb8c6d9e2/rust/pact_models/src/generators/date_expression_parser.rs)
  are MIT behavioral references. Cookie rendering follows the public fields and
  wire order of moonbitlang/async 0.22.5 src/http/cookie.mbt (Apache-2.0,
  Copyright 2025 International Digital Economy Academy). The CLI runs
  Pact Verifier v1.5.2 as a separate process. No executable is bundled.
