# Pact V3 response vectors (MIT)

JSON files are copies from `testcases/response/body` (with trailing whitespace
normalized) and
[`testcases/response/headers`](https://github.com/pact-foundation/pact-specification/tree/c1aba5c7a168690e6742eff800e38f9aa1e74c3a/testcases/response/headers)
at
[pact-specification c1aba5c7a168690e6742eff800e38f9aa1e74c3a](https://github.com/pact-foundation/pact-specification/tree/c1aba5c7a168690e6742eff800e38f9aa1e74c3a/testcases/response/body).
The repository license is reproduced here from master commit
[2746817263962c3c470e2f16157153eb78c299bd](https://github.com/pact-foundation/pact-specification/blob/2746817263962c3c470e2f16157153eb78c299bd/LICENSE).
The V3 branch itself has no separate license file.

Eighteen selected cases cover literal and typed matches for scalars, arrays,
flat records, omitted bodies and JSON Content-Type with a UTF-8 parameter.
All are checked against the original match flags, including the field wildcard case.

`upstream_test.mbt` retains each expected response body/header/rule unchanged,
adds status 200 and a synthetic GET request, and serializes the actual JSON body
for the public matcher. It compares the result with the original `match` flag.
The omitted-body vector asserts that an undeclared body places no constraint on
the actual body. XML, decimal, message and request-matching cases are outside this suite.

Regenerate the portable embedded data without network access:

```sh
moon run checks/import-vectors.mbtx
moon fmt
moon test --target wasm --deny-warn
```
