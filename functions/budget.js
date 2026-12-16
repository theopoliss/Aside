"use strict";

// The caller scopes the document to the trial account or a verified renewal
// period and applies reserve inside a transaction. Balances never use floats.
const trial = { audioMs: 300_000, textNano: 15_000_000 };
const monthly = { audioMs: 18_000_000, textNano: 600_000_000 };

function limits(paid) {
  if (typeof paid !== "boolean") throw new TypeError("Expected a verified subscription flag.");
  return paid ? monthly : trial;
}

function count(value) {
  if (!Number.isSafeInteger(value) || value < 0) {
    throw new RangeError("Expected a nonnegative safe integer.");
  }
  return value;
}

function counters(value) {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    throw new TypeError("Expected usage counters.");
  }
  return {
    audioMs: Object.hasOwn(value, "audioMs") ? count(value.audioMs) : 0,
    textNano: Object.hasOwn(value, "textNano") ? count(value.textNano) : 0,
  };
}

function reserve(current = {}, charge, paid = false) {
  const limit = limits(paid);
  const used = counters(current);
  const add = counters(charge);
  if (Object.keys(charge).some(key => key !== "audioMs" && key !== "textNano")) {
    throw new TypeError("Unknown charge unit.");
  }
  if (add.audioMs > limit.audioMs - used.audioMs) {
    throw Object.assign(new Error("This recording exceeds your remaining AI minutes."), { status: 402 });
  }
  if (add.textNano > limit.textNano - used.textNano) {
    throw Object.assign(new Error("You’ve reached your AI text limit."), { status: 402 });
  }
  return { audioMs: used.audioMs + add.audioMs, textNano: used.textNano + add.textNano };
}

function usage(current = {}, paid = false) {
  const limit = limits(paid);
  const used = counters(current);
  return {
    remainingSeconds: Math.max(0, Math.floor((limit.audioMs - used.audioMs) / 1000)),
    limitSeconds: limit.audioMs / 1000,
    subscribed: paid,
    textRemaining: used.textNano < limit.textNano,
  };
}

// Nanodollars per token. Embeddings only bill input tokens.
function tokenCost(input, output = 0, embedding = false) {
  if (typeof embedding !== "boolean") throw new TypeError("Expected an embedding flag.");
  count(input);
  count(output);
  if (embedding && output !== 0) throw new RangeError("Embeddings have no output tokens.");
  return count(embedding ? input * 20 : input * 100 + output * 500);
}

module.exports = { reserve, usage, tokenCost };
