const { test } = require("node:test");
const assert = require("node:assert/strict");
const { createCapacity } = require("../functions/ai-capacity");

function setup(dailyLimit, response = () => new Response(null, { status: 200 })) {
  let state = {};
  let time = Date.parse("2026-11-28T10:00:00Z");
  let calls = 0;
  const service = createCapacity({
    dailyLimit,
    now: () => time,
    store: {
      async read() { return state; },
      async update(change) { state = change(state); },
    },
    async upstreamFetch() { calls += 1; return response(); },
  });
  return { service, advance: (ms) => { time += ms; }, calls: () => calls };
}

test("100 simultaneous requests share one rolling limit and daily budget", async () => {
  const { service, advance, calls } = setup(23);
  const requests = await Promise.allSettled(Array.from({ length: 100 }, () => service.fetch("test")));
  assert.equal(calls(), 20);
  assert.equal(requests.filter((r) => r.status === "rejected" && r.reason.beforeUpstream).length, 80);
  assert.equal((await service.status()).remainingRequests, 3);
  advance(60_000);
  for (let i = 0; i < 3; i++) await service.fetch("test");
  await assert.rejects(service.fetch("test"), { statusCode: 429, beforeUpstream: true });
  assert.equal((await service.status()).remainingRequests, 0);
  advance(86_400_000);
  assert.equal((await service.status()).remainingRequests, 23);
});

test("Upstream 429 pauses all features until the provider retry time", async () => {
  const { service, advance, calls } = setup(50, () => new Response(null, { status: 429, headers: { "Retry-After": "120" } }));
  assert.equal((await service.fetch("test")).status, 429);
  assert.equal((await service.status()).availableAt, "2026-11-28T10:02:00.000Z");
  await assert.rejects(service.fetch("test"), { statusCode: 429 });
  assert.equal(calls(), 1);
  advance(120_000);
  assert.equal((await service.status()).availableAt, null);
  assert.equal((await service.status()).remainingRequests, 49);
});
