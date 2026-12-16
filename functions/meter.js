"use strict";

const { reserve, usage } = require("./budget");

// Both reservations happen before provider calls. Charge by verified renewal
// period (or the stable one-time allocation), including across reinstalls.
function meter(db, identity, now = new Date()) {
  const paid = !!identity.period;
  const account = db.collection("allowances").doc(identity.period || identity.account);
  const day = now.toISOString().slice(0, 10);
  const daily = db.collection("daily").doc((identity.sandbox ? "test-" : "live-") + day);
  const cap = identity.sandbox ? 2_000_000_000 : 20_000_000_000;
  function check(state) {
    if (state?.revoked || (identity.expiresAt && identity.expiresAt <= Date.now())) {
      throw Object.assign(new Error("Subscription no longer active. Try Restore Purchases."), { status: 402 });
    }
    return state;
  }
  return {
    async balance() { return usage(check((await account.get()).data()), paid); },
    async hold(charge) {
      const { audioMs = 0, textNano = 0 } = charge;
      const estimate = audioMs * 75 + textNano;
      await db.runTransaction(async tx => {
        const [user, total] = await tx.getAll(account, daily);
        const next = reserve(check(user.data()), charge, paid);
        const spent = total.data()?.spent || 0;
        if (spent + estimate > cap) {
          throw Object.assign(new Error("AI capacity reached. Try again tomorrow."), { status: 429 });
        }
        tx.set(account, { ...user.data(), ...next });
        tx.set(daily, { spent: spent + estimate });
      });
      // Called once after a definite rejection or measured text usage. Ambiguous
      // network failures keep the reservation so retries can't bypass the cap.
      let closed = false;
      return async function settle(actual) {
        if (closed || !Number.isSafeInteger(actual) || actual < 0) throw new Error("Invalid settlement.");
        closed = true;
        const difference = estimate - actual;
        if (!difference) return;
        await db.runTransaction(async tx => {
          const [user, total] = await tx.getAll(account, daily);
          const updated = user.data();
          if (audioMs) {
            if (actual !== 0) throw new Error("Invalid audio settlement.");
            updated.audioMs -= audioMs;
          } else {
            updated.textNano -= difference;
          }
          tx.set(account, updated);
          tx.set(daily, { spent: total.data().spent - difference });
        });
      };
    },
  };
}
async function applyNotification(db, { period, changedAt, revoked }) {
  const ref = db.collection("allowances").doc(period);
  await db.runTransaction(async tx => {
    const [doc] = await tx.getAll(ref);
    if ((doc.data()?.changedAt ?? 0) >= changedAt) return;
    tx.set(ref, { ...doc.data(), changedAt, revoked });
  });
}

module.exports = { meter, applyNotification };
