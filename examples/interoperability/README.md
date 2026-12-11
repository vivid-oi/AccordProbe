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
array cardinality, response media type, repeated query values, regex, numeric
type distinctions and decimal equality. The runner
checks the exit status, actual HTTP request and both structured reports. A
process failure without a verification report fails the test. The GitHub
Actions workflow runs this suite on Linux with the npm lockfile.

Pact JS is pinned to **16.0.4** and the npm Pact CLI to **19.0.1**. Its
`pact verifier --version` reports **v1.5.2**. These packages are test-only.
The runner disables Pact telemetry and uses no broker or external provider.

| Case | AccordProbe | Pact Verifier v1.5.2 |
| --- | --- | --- |
| Expected `charset=utf-8`, actual `Charset=UTF-8` | Pass | Header mismatch |

This case asserts each verdict explicitly. A changed verdict on either side
fails CI, including when a future reference version resolves the difference.
