const { test } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const source = fs.readFileSync(path.join(__dirname, "../functions/index.js"), "utf8");

function api(fetch) {
  const context = {
    exports: {}, AbortSignal, console: { error() {} }, fetch,
    require(name) {
      if (name === "firebase-functions/v2/https") return { onRequest: (_, handler) => handler };
      if (name === "firebase-functions/params") return { defineSecret: () => ({ value: () => "test-only" }) };
      if (name === "./localization") return require("../functions/localization");
      if (name === "./category-policy") return require("../functions/category-policy");
      if (name === "./category-audit") return require("../functions/category-audit");
      if (name === "./ai-capacity") return { getCapacity: () => ({ fetch }) };
      if (name === "./chat-quota") return { getService: () => ({ user: async () => "test-user", fetchFor: () => fetch }) };
      throw Error(name);
    },
  };
  vm.runInNewContext(source, context);
  return async (transactions, route = "/api/categorize", extra = {}, headers = { "x-tengely-ai-consent": "2026-11-17-v1" }) => {
    const response = { code: null, body: null, set() {}, status(code) { this.code = code; return this; }, json(body) { this.body = body; } };
    await context.exports.openrouterProxy({ method: "POST", path: route, headers, body: { transactions, ...extra } }, response);
    return response;
  };
}
const row = (id, amount = -100) => ({ id, amount, merchant: "Test", details: "Purchases Test", currentCategory: "shopping" });

test("Chat language is scoped per request, including retries and complete fallbacks", async () => {
  const payloads = [];
  const call = api(async (_, options) => {
    payloads.push(JSON.parse(options.body));
    return { ok: true, json: async () => ({ choices: [{ message: { tool_calls: [{ function: {
      name: "review_transactions", arguments: JSON.stringify({ reply: "Here are the results:", changes: [] }),
    } }] } }] }) };
  });
  const response = await call([row("a")], "/api/chat", { message: "Review this payment" }, {
    "x-tengely-ai-consent": "2026-11-17-v1", "x-tengely-language": "en",
  });
  assert.equal(response.code, 200);
  assert.equal(payloads.length, 2);
  assert.match(payloads[0].messages[1].content, /Reply and write all change reasons in English/);
  assert.match(payloads[1].messages[1].content, /Reply and write all change reasons in English/);
  assert.match(response.body.reply, /Could not produce a complete reply/);
  await call([row("a")], "/api/chat", { message: "Проверь платёж" });
  assert.match(payloads[2].messages[1].content, /Reply and write all change reasons in Russian/);
});

test("English audit localizes deterministic evidence and consent errors", async () => {
  const call = api(async (_, options) => {
    assert.match(JSON.parse(options.body).messages[1].content, /Response language: English/);
    return { ok: true, json: async () => ({ choices: [{ message: { tool_calls: [{ function: {
      name: "audit_categories", arguments: JSON.stringify({ assessments: [{ id: "1", category: "shopping", needsReview: false, reason: "Merchant" }] }),
    } }] } }] }) };
  });
  const headers = { "x-tengely-ai-consent": "2026-11-17-v1", "x-tengely-language": "en" };
  const response = await call([{ ...row("a"), details: "Purchases SUBSCR" }], "/api/category-audit", {}, headers);
  assert.equal(response.body.assessments[0].reason, "Explicit subscription marker");
  assert.equal(response.body.assessments[0].category, "subscriptions");
  const denied = await call([row("a")], "/api/chat", {}, { "x-tengely-language": "en" });
  assert.equal(denied.code, 403);
  assert.match(denied.body.error, /^AI processing requires/);
});

test("Every financial AI route refuses missing/outdated consent before model calls", async () => {
  const call = api(() => { throw Error("must not contact AI"); });
  for (const route of ["/api/chat", "/api/categorize", "/api/category-audit", "/api/missions"]) {
    for (const headers of [{}, { "x-tengely-ai-consent": "old" }]) {
      const result = await call([row("a")], route, { message: "Test" }, headers);
      assert.equal(result.code, 403);
      assert.equal(result.body.code, "AI_CONSENT_REQUIRED");
    }
  }
});

test("Category audit endpoint returns only proposals for provided operations", async () => {
  const call = api(async () => ({ ok: true, json: async () => ({ choices: [{ message: { tool_calls: [{ function: {
    name: "audit_categories", arguments: JSON.stringify({ assessments: [
      { id: "1", category: "cafes", needsReview: false, reason: "Это кафе", amount: 10000 },
      { id: "invented", category: "food", needsReview: true, reason: "Invented" },
    ] }),
  } }] } }] }) }));
  const response = await call([row("a")], "/api/category-audit");
  assert.equal(response.code, 200);
  assert.equal(response.body.assessments.length, 1);
  assert.equal(response.body.assessments[0].needsReview, true);
  assert.equal("amount" in response.body.assessments[0], false);
  assert.equal((await call(Array.from({ length: 41 }, (_, i) => row(String(i))), "/api/category-audit")).code, 400);
});

for (const amount of [0, NaN, Infinity, -Infinity, 1e13, "100", null, true]) {
  test(`Reject invalid money: ${String(amount)}`, async () => {
    const response = await api(() => { throw Error("must not call model"); })([row("a", amount)]);
    assert.equal(response.code, 400);
  });
}
test("Reject duplicate IDs and excessive batches", async () => {
  const call = api(() => { throw Error("must not call model"); });
  assert.equal((await call([row("a"), row("a")])).code, 400);
  assert.equal((await call(Array.from({ length: 121 }, (_, i) => row(String(i))))).code, 400);
  assert.equal((await call([row("x".repeat(1025))])).code, 400);
});
test("Mission goals reject non-finite and negative amounts before calling the model", async () => {
  const call = api(() => { throw Error("must not call model"); });
  for (const goal of [null, { targetAmount: Infinity, savedAmount: 0 }, { targetAmount: 100, savedAmount: -1 }, { targetAmount: 0, savedAmount: 0 }]) {
    assert.equal((await call([row("a")], "/api/missions", { goal })).code, 400);
  }
});
test("Long IDs with the same first 200 characters remain distinct", async () => {
  const ids = ["x".repeat(201) + "a", "x".repeat(201) + "b"];
  const response = await api(async () => ({ ok: true, json: async () => ({ choices: [{ message: { tool_calls: [{ function: {
    name: "categorize_transactions", arguments: JSON.stringify({ categories: ids.map((id) => ({ id, category: "cafes" })) }),
  } }] } }] }) }))(ids.map((id) => row(id)));
  assert.equal(response.code, 200);
  assert.deepEqual(Array.from(response.body.categories, (item) => item.id), ids);
  assert.ok(response.body.categories.every((item) => item.category === "cafes"));
});
test("Timeouts return a retryable 504 instead of an unexplained 500", async () => {
  const response = await api(async () => { const error = Error("timed out"); error.name = "TimeoutError"; throw error; })([row("a")]);
  assert.equal(response.code, 504);
  assert.match(response.body.error, /не успел ответить/);
});
test("Retry of an incomplete chat response shares the same overall timeout", async () => {
  const signals = [];
  const call = api(async (_, options) => {
    signals.push(options.signal);
    return { ok: true, json: async () => ({ choices: [{ message: { tool_calls: [{ function: {
      name: "review_transactions", arguments: JSON.stringify({ reply: signals.length === 1 ? "Вот что нашёл:" : "Проверка завершена.", changes: [] }),
    } }] } }] }) };
  });
  const response = await call([row("a")], "/api/chat", { message: "Проверь операцию" });
  assert.equal(response.code, 200);
  assert.equal(signals.length, 2);
  assert.equal(signals[0], signals[1]);
  assert.equal(response.body.reply, "Проверка завершена.");
});
