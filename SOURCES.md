# Sources and licenses

- Implementation and synthetic test contracts are authored for this project,
  Apache-2.0. No production adoption or production capture is claimed.
- `json.mbt` adapts the duplicate-key scanner from MetricStitch commit
  `245578ebca3f739add2bc87266150c64390fcd2c`, Apache-2.0.
  https://github.com/vivid-oi/MetricStitch/blob/245578ebca3f739add2bc87266150c64390fcd2c/json_input.mbt
  Root LICENSE reuses that project's standard Apache-2.0 license text.
- Pact V3 format and response matching are behavioral references. No reference
  implementation code or upstream test fixture is copied in this milestone.
  https://github.com/pact-foundation/pact-specification (MIT)
  https://docs.pact.io/implementation_guides/rust/pact_matching
- The narrowly implemented rules are not full conformance; upstream official
  vectors/reference-engine differential validation remain planned.
- HTTP, timeout, filesystem and subprocess I/O use `moonbitlang/async` 0.22.5,
  Apache-2.0: https://github.com/moonbitlang/async . This dependency is not vendored.
  The CLI's target-specific process exit binding follows the existing
  MetricStitch CLI pattern (same source repository/license noted above).
