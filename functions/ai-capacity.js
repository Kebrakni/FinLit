const MINUTE = 60_000;
const DAY = 86_400_000;
const MINUTE_LIMIT = 20;

function createCapacity({ store, upstreamFetch, now = Date.now, dailyLimit = 50 }) {
  function snapshot(state, time) {
    const day = Math.floor(time / DAY);
    const sent = state.day === day ? state.sent : 0;
    const recent = (state.recent || []).filter((stamp) => stamp > time - MINUTE);
    const resetsAt = (day + 1) * DAY;
    const availableAt = Math.max(
      state.cooldownUntil || 0,
      sent >= dailyLimit ? resetsAt : 0,
      recent.length >= MINUTE_LIMIT ? recent[0] + MINUTE : 0,
    );
    return { day, sent, recent, resetsAt, availableAt };
  }

  return {
    async status() {
      const state = await store.read();
      const time = now();
      const { sent, resetsAt, availableAt } = snapshot(state, time);
      return {
        dailyLimit,
        remainingRequests: Math.max(0, dailyLimit - sent),
        resetsAt: new Date(resetsAt).toISOString(),
        availableAt: availableAt > time ? new Date(availableAt).toISOString() : null,
      };
    },
    async fetch(url, options) {
      try {
        options?.signal?.throwIfAborted();
        await store.update((state) => {
          const time = now();
          const { day, sent, recent, availableAt } = snapshot(state, time);
          if (availableAt > time) {
            const error = new Error("Shared AI quota reached");
            error.statusCode = 429;
            throw error;
          }
          return { day, sent: sent + 1, recent: [...recent, time], cooldownUntil: state.cooldownUntil || 0 };
        });
        options?.signal?.throwIfAborted();
      } catch (error) {
        error.beforeUpstream = true;
        if (error.code === 10) error.statusCode = 429; // Firestore contention after transaction retries.
        throw error;
      }
      const response = await upstreamFetch(url, options);
      if (response.status === 429) {
        const time = now();
        const retryAfter = response.headers?.get("retry-after");
        const seconds = Number(retryAfter);
        const retryAt = !retryAfter ? time + MINUTE
          : Number.isFinite(seconds) ? time + seconds * 1000 : Date.parse(retryAfter);
        const cooldownUntil = Math.min(time + DAY, Math.max(time + MINUTE, retryAt || 0));
        await store.update((state) => ({ ...state, cooldownUntil: Math.max(state.cooldownUntil || 0, cooldownUntil) }));
      }
      return response;
    },
  };
}

let service;
function getCapacity() {
  if (service) return service;
  const { initializeApp, getApps } = require("firebase-admin/app");
  const { getFirestore } = require("firebase-admin/firestore");
  if (!getApps().length) initializeApp();
  const db = getFirestore();
  const ref = db.collection("_aiCapacity").doc("openrouter");
  const configuredLimit = Number(process.env.TENGELY_AI_DAILY_REQUESTS || 50);
  service = createCapacity({
    dailyLimit: Number.isSafeInteger(configuredLimit) && configuredLimit >= 1 && configuredLimit <= 1000 ? configuredLimit : 50,
    upstreamFetch: (...args) => fetch(...args),
    store: {
      async read() { return (await ref.get()).data() || {}; },
      async update(change) {
        await db.runTransaction(async (transaction) => {
          const state = (await transaction.get(ref)).data() || {};
          transaction.set(ref, change(state));
        });
      },
    },
  });
  return service;
}

module.exports = { createCapacity, getCapacity };
