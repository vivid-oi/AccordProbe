# Pact JS and MoonBit interoperability

Run from the repository root with Node.js 22 or newer and the MoonBit toolchain
pinned in the CI workflow.

```sh
moon update
npm ci --prefix examples/pact-js
moon run --target wasm examples/interoperability
```

The MoonBit test runner starts a loopback HTTP provider on an OS-assigned port.
The [JavaScript consumer test](../pact-js/consumer.test.cjs) runs its API client
against a Pact JS mock. Pact JS writes a V3 file to a temporary directory, and
both AccordProbe and the official Pact Verifier read it unchanged. A numeric ID
change passes the consumer's type rule. A change from `paid` to `cancelled`
fails, and the AccordProbe JSON report identifies `/body/state`.

The differential cases run both executables with the same Pact and HTTP response.
They cover an omitted or empty body, a JSON null field, scalar type matching,
dictionary values with renamed keys and one bad value, array cardinality, response media type, repeated query values, whole-value regex, numeric
type distinctions, 19-digit identifiers, response generators and decimal equality. The runner
checks the exit status, actual HTTP request and both structured reports. A
process failure without a verification report fails the test. The GitHub
Actions workflow runs this suite on Linux with the npm lockfile.

Pact JS is pinned to **16.0.4** and the npm Pact CLI to **19.0.1**. Its
`pact verifier --version` reports **v1.5.2**. Pact JS is test-only. The CLI also powers the optional `--reference` mode.
The suite launches the reference mode on the generated HTTP contract and on the asynchronous contract with a live state endpoint. It checks setup, delivery and teardown on success, failure and retry.
The runner disables Pact telemetry and uses no broker or external provider.

| Case | AccordProbe | Pact Verifier v1.5.2 |
| --- | --- | --- |
| Expected `charset=utf-8`, actual `Charset=UTF-8` | Header mismatch | Header mismatch |

This case asserts each verdict explicitly. A changed verdict on either side
fails CI, so a version upgrade requires review.

The extended CLI batch adds 120 reproducible HTTP interactions across integer, number, regex, boolean type, string type and URL-encoded forms. The provider also checks the bytes of each form request. Each family has ten positive and ten negative instances. Both runners send requests to the same provider. Results join by unique description. The check fails on missing, duplicate or unexpected rows, execution errors, a wrong mismatch path or a verdict change. A per-row disagreement prints the isolated synthetic interaction and actual body. This reduces a batch to one case without minimizing individual payloads.

A second batch holds 33 interactions, mostly in pairs of accepted and rejected replies, in one file with Pact Broker fields and empty rule categories. It covers empty object and `null` body examples, equality below a type rule, header list spacing, rules on list headers, the V3 `date` format key, YAML text and encoded paths. It also covers number rules on a header and in XML, XML list items, bodies without a declared `Content-Type`, request values taken from recorded state parameters, optional fields recorded as `null` and XML rules that name a position. Both verifiers must return the expected verdict for each description.
