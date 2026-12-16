"use strict";

const { createHash } = require("node:crypto");
const { readFileSync } = require("node:fs");
const { join } = require("node:path");
const {
  SignedDataVerifier, Environment, Type,
} = require("@apple/app-store-server-library");

const bundle = "com.theoluo.journal";
const monthly = "com.theoluo.journal.plus.monthly";
const roots = ["AppleRootCA-G2.cer", "AppleRootCA-G3.cer"].map(name =>
  readFileSync(join(__dirname, "certs", name)));
const verifiers = new Map();

function reject() {
  throw new Error("Invalid App Store transaction.");
}

function checkJWS(value) {
  if (typeof value !== "string" || !value.length || value.length > 32768) reject();
}

function verifierFor(appJWS, notification = false) {
  // This untrusted hint selects one of two *verifying* configurations. Apple's
  // library checks the signed environment and bundle for both transactions.
  // Never pass client-supplied environment strings to the library (local modes
  // bypass signature validation).
  let hint;
  try {
    const payload = appJWS.split(".")[1];
    const decoded = JSON.parse(Buffer.from(payload, "base64url").toString("utf8"));
    hint = notification ? (decoded.data || decoded.summary || decoded.appData)?.environment : decoded.receiptType;
  } catch {
    reject();
  }
  const sandbox = hint === Environment.SANDBOX;
  if (!sandbox && hint !== Environment.PRODUCTION) reject();
  let appleId;
  if (!sandbox) {
    const configured = process.env.APP_APPLE_ID;
    if (!/^[1-9][0-9]*$/.test(configured) || !Number.isSafeInteger(Number(configured))) {
      throw new Error("APP_APPLE_ID must be a positive App Store app ID.");
    }
    appleId = Number(configured);
  }
  const environment = sandbox ? Environment.SANDBOX : Environment.PRODUCTION;
  const key = environment + ":" + appleId;
  if (!verifiers.has(key)) {
    // Enable certificate validity and online revocation checks. Reuse the
    // verifier's certificate cache between invocations, never entitlements.
    verifiers.set(key, new SignedDataVerifier(roots, true, environment, bundle, appleId));
  }
  return verifiers.get(key);
}

function digest(...components) {
  return createHash("sha256").update(JSON.stringify(components)).digest("hex");
}

async function verifyApple(appJWS, subscriptionJWS) {
  checkJWS(appJWS);
  if (subscriptionJWS != null) checkJWS(subscriptionJWS);
  const verifier = verifierFor(appJWS);
  const app = await verifier.verifyAndDecodeAppTransaction(appJWS);
  const id = app.appTransactionId;
  // Apple defines appTransactionId as an opaque string. Do not coerce to Number.
  if (typeof id !== "string" || !id || id.length > 256 || /[\s\x00-\x1f\x7f]/.test(id) || /^0+$/.test(id)) reject();
  const account = digest(app.receiptType, id);
  const sandbox = app.receiptType === Environment.SANDBOX;
  if (subscriptionJWS == null) {
    return { account, period: null, expiresAt: null, sandbox };
  }

  const sub = await verifier.verifyAndDecodeTransaction(subscriptionJWS);
  const now = Date.now();
  if (sub.appTransactionId !== id || sub.environment !== app.receiptType ||
      sub.productId !== monthly || sub.type !== Type.AUTO_RENEWABLE_SUBSCRIPTION ||
      sub.revocationDate != null || sub.revocationReason != null || sub.revocationType != null ||
      sub.isUpgraded === true || typeof sub.transactionId !== "string" ||
      !/^[1-9][0-9]{0,63}$/.test(sub.transactionId) ||
      !Number.isSafeInteger(sub.purchaseDate) || sub.purchaseDate <= 0 || sub.purchaseDate > now ||
      !Number.isSafeInteger(sub.expiresDate) || sub.expiresDate <= now) reject();

  // Each renewal has a distinct transactionId. Re-signing the same purchase
  // does not start a new allowance. A JWS only reflects refunds known at signing.
  const period = digest(app.receiptType, id, sub.transactionId);
  return { account, period, expiresAt: sub.expiresDate, sandbox };
}

// Reject replay of an older signed receipt after a refund notification. The
// signed event is verified independently from its nested transaction.
async function verifyNotification(signed) {
  checkJWS(signed);
  const verifier = verifierFor(signed, true);
  const event = await verifier.verifyAndDecodeNotification(signed);
  if (!["REFUND", "REFUND_REVERSED", "REVOKE"].includes(event.notificationType)) return null;
  const sub = await verifier.verifyAndDecodeTransaction(event.data.signedTransactionInfo);
  if (sub.productId !== monthly) return null;
  if (!sub.appTransactionId || !sub.transactionId || !Number.isSafeInteger(event.signedDate)) reject();
  return {
    period: digest(sub.environment, sub.appTransactionId, sub.transactionId),
    changedAt: event.signedDate, revoked: event.notificationType !== "REFUND_REVERSED",
  };
}

module.exports = { verifyApple, verifyNotification };
