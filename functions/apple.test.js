"use strict";

const { test } = require("node:test");
const assert = require("node:assert/strict");
const { Environment, Type, SignedDataVerifier } = require("@apple/app-store-server-library");
const { verifyApple } = require("./apple");

const app = {
  bundleId: "com.theoluo.journal",
  appAppleId: 1234567890,
  appTransactionId: "71134",
  receiptType: Environment.PRODUCTION,
};

const purchase = {
  bundleId: app.bundleId,
  environment: app.receiptType,
  appTransactionId: app.appTransactionId,
  productId: "com.theoluo.journal.plus.monthly",
  type: Type.AUTO_RENEWABLE_SUBSCRIPTION,
  transactionId: "10000012345678901",
  purchaseDate: Date.now() - 10000,
  expiresDate: Date.now() + 3600000,
};

function fixture(claims) {
  return "e30." + Buffer.from(JSON.stringify(claims)).toString("base64url") + ".fake";
}

function configure(t) {
  const previous = process.env.APP_APPLE_ID;
  process.env.APP_APPLE_ID = String(app.appAppleId);
  t.after(() => {
    if (previous === undefined) delete process.env.APP_APPLE_ID;
    else process.env.APP_APPLE_ID = previous;
  });
}

function mockSignedClaims(t) {
  configure(t);
  // Replace the signature step only. Exercise Apple's actual app ID, bundle
  // and environment checks and keep the mock scoped to each test.
  t.mock.method(SignedDataVerifier.prototype, "verifyJWT", async function (token) {
    assert.equal(this.enableOnlineChecks, true);
    if (token === "invalid") throw new Error("bad signature");
    return JSON.parse(Buffer.from(token.split(".")[1], "base64url"));
  });
}

test("real verifier rejects unsigned data, malformed input and local environments", async t => {
  configure(t);
  for (const value of [undefined, null, {}, "", "x".repeat(32769), "malformed", fixture(app),
    fixture({ ...app, receiptType: Environment.SANDBOX }),
    fixture({ ...app, receiptType: Environment.XCODE }),
    fixture({ ...app, receiptType: Environment.LOCAL_TESTING })]) {
    await assert.rejects(verifyApple(value));
  }
});

test("trial account remains stable across purchase, restore and renewal", async t => {
  mockSignedClaims(t);
  const trial = await verifyApple(fixture(app));
  assert.match(trial.account, /^[0-9a-f]{64}$/);
  assert.deepEqual(trial, { account: trial.account, period: null, expiresAt: null, sandbox: false });
  const paid = await verifyApple(fixture(app), fixture(purchase));
  assert.match(paid.period, /^[0-9a-f]{64}$/);
  assert.deepEqual(paid, { account: trial.account, period: paid.period, expiresAt: purchase.expiresDate, sandbox: false });
  assert.deepEqual(await verifyApple(fixture(app), fixture({ ...purchase, signedDate: Date.now() })), paid);
  const next = await verifyApple(fixture(app), fixture({ ...purchase, transactionId: "10000012345678902" }));
  assert.equal(next.account, trial.account);
  assert.notEqual(next.period, paid.period);
});

test("sandbox signs in separately and cannot mix transactions with production", async t => {
  mockSignedClaims(t);
  const sandbox = fixture({ ...app, receiptType: Environment.SANDBOX, appAppleId: undefined });
  const renewal = fixture({ ...purchase, environment: Environment.SANDBOX });
  const prod = await verifyApple(fixture(app), fixture(purchase));
  const testUser = await verifyApple(sandbox, renewal);
  assert.equal(testUser.sandbox, true);
  assert.notEqual(testUser.account, prod.account);
  assert.notEqual(testUser.period, prod.period);
  await assert.rejects(verifyApple(sandbox, fixture(purchase)));
  await assert.rejects(verifyApple(fixture(app), renewal));
});

test("rejects mismatches, unusable IDs and inactive entitlements instead of granting trial", async t => {
  mockSignedClaims(t);
  for (const change of [{ bundleId: "other" }, { appAppleId: 789 }, { appTransactionId: undefined },
    { appTransactionId: " " }, { appTransactionId: "0" }, { appTransactionId: 71134 }]) {
    await assert.rejects(verifyApple(fixture({ ...app, ...change })));
  }
  for (const change of [
    { bundleId: "other" }, { productId: "different" }, { type: Type.CONSUMABLE },
    { appTransactionId: "71135" }, { appTransactionId: undefined }, { transactionId: "" },
    { transactionId: 100 }, { transactionId: "0" }, { transactionId: "invalid" },
    { expiresDate: Date.now() }, { expiresDate: undefined }, { purchaseDate: Date.now() + 60000 },
    { revocationDate: Date.now() }, { revocationReason: 0 }, { revocationType: "REFUND" }, { isUpgraded: true },
  ]) {
    await assert.rejects(verifyApple(fixture(app), fixture({ ...purchase, ...change })));
  }
  await assert.rejects(verifyApple(fixture(app), "invalid"), /bad signature/);
  await assert.rejects(verifyApple(fixture(app), ""));
  delete process.env.APP_APPLE_ID;
  await assert.rejects(verifyApple(fixture(app)), /APP_APPLE_ID/);
});

test("signed refund is bound to the same verified period and environment", async t => {
  const { verifyNotification } = require("./apple");
  mockSignedClaims(t);
  const paid = await verifyApple(fixture(app), fixture(purchase));
  const data = { ...app, environment: purchase.environment, signedTransactionInfo: fixture(purchase) };
  const event = { data, signedDate: Date.now(), notificationType: "REFUND" };
  assert.deepEqual(await verifyNotification(fixture(event)),
    { period: paid.period, changedAt: event.signedDate, revoked: true });
  await assert.rejects(verifyNotification(fixture({ ...event, data: { ...data, bundleId: "other" } })));
  await assert.rejects(verifyNotification(fixture({ ...event, data: { ...data, signedTransactionInfo: "invalid" } })));
  assert.equal(await verifyNotification(fixture({ ...event, notificationType: "TEST" })), null);
});
