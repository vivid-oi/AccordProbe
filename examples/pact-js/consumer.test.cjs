const assert = require("node:assert/strict");
const test = require("node:test");
const { PactV3, MatchersV3 } = require("@pact-foundation/pact");

async function readOrder(origin) {
  const response = await fetch(new URL("/orders/7", origin));
  if (!response.ok) throw new Error(`Order API returned ${response.status}`);
  const { id, state } = await response.json();
  return { id, state };
}

test("the orders UI reads a paid order", async () => {
  const provider = new PactV3({
    consumer: "pact-js-orders-ui",
    provider: "moonbit-orders-api",
    dir: process.env.ACCORDPROBE_PACT_DIR,
    logLevel: "error",
  });

  await provider
    .uponReceiving("a request for order seven")
    .withRequest({ method: "GET", path: "/orders/7" })
    .willRespondWith({
      status: 200,
      headers: { "Content-Type": "application/json" },
      body: { id: MatchersV3.like(7), state: "paid" },
    })
    .executeTest(async ({ url }) => {
      assert.deepEqual(await readOrder(url), { id: 7, state: "paid" });
    });
});
