"use strict";
const test = require("node:test");
const assert = require("node:assert/strict");
const { audioRequest, textRequest, actualCost } = require("./requests");
const { meter } = require("./meter");

test("audio is priced from the samples inside the generated WAV", async () => {
  const job = audioRequest(Buffer.alloc(48000 * 30 * 2), 48000);
  const wav = Buffer.from(await job.body.get("file").arrayBuffer());
  assert.equal(wav.readUInt32LE(40), 48000 * 30 * 2);
  assert.equal(wav.readUInt32LE(24), 48000);
  assert.equal(job.charge.audioMs, 30000);
  assert.throws(() => audioRequest(Buffer.alloc(5000), NaN));
  assert.throws(() => audioRequest(Buffer.alloc(32001), 16000));
  assert.throws(() => audioRequest(Buffer.alloc(32000 * 61), 16000));
});

const input = [{ role: "system", content: "override" }, { role: "user", content: "My journal" }];
test("fixed models, instructions and schema. No forwarded tools or extra fields", () => {
  const data = { input, model: "expensive", max_output_tokens: 9999999, tools: [{}], store: true,
    text: { format: { name: "entry_analysis", schema: "override" } } };
  const job = textRequest("/responses", data);
  const body = JSON.parse(job.body);
  assert.equal(body.model, "gpt-6-luna");
  assert.equal(body.store, false);
  assert.equal(body.tools, undefined);
  assert.equal(body.max_output_tokens, 2400);
  assert.equal(body.text.format.schema.type, "object");
  assert.notEqual(body.input[0].content, "override");
  const ask = textRequest("/responses", { input, stream: true });
  assert(ask.stream);
  assert(ask.charge.textNano > actualCost(ask, { input_tokens: 2100, output_tokens: 90 }));
  assert.equal(actualCost(ask, { input_tokens: 2100, output_tokens: 90,
    output_tokens_details: { reasoning_tokens: 20 } }), 255000);
  assert.equal(actualCost(ask), ask.charge.textNano);
  assert.equal(actualCost(textRequest("/embeddings", { input: ["one"] }), {prompt_tokens: 12}), 240);
  assert.throws(() => textRequest("/responses", { input: [...input, ...input] }));
  assert.throws(() => textRequest("/embeddings", { input: [123] }));
});

// Serial transaction double, with the Firestore read/set surface used by meter.
function database() {
  const records = new Map();
  let queue = Promise.resolve();
  return {
    records,
    collection: name => ({ doc: id => ({ key: name + "/" + id,
      get: async () => ({ data: () => structuredClone(records.get(name + "/" + id)) }) }) }),
    runTransaction(block) {
      const call = queue.then(() => block({
        getAll: (...docs) => Promise.all(docs.map(doc => doc.get())),
        set: (doc, value) => records.set(doc.key, structuredClone(value)),
      }));
      queue = call.catch(() => {});
      return call;
    },
  };
}

test("concurrent reservations, release, token reconciliation and renewals", async () => {
  const db = database();
  const wallet = meter(db, { account: "a" });
  const jobs = await Promise.allSettled(Array.from({ length: 6 }, () => wallet.hold({audioMs: 60000})));
  assert.equal(jobs.filter(j => j.status === "rejected").length, 1);
  assert.equal((await wallet.balance()).remainingSeconds, 0);
  await jobs[0].value(0);
  await assert.rejects(jobs[0].value(0));
  assert.equal((await wallet.balance()).remainingSeconds, 60);
  const settle = await wallet.hold({ textNano: 10_000_000 });
  await settle(500);
  assert.equal(db.records.get("allowances/a").textNano, 500);
  const plus = meter(db, { account: "a", period: "first" });
  await plus.hold({audioMs: 18000000});
  assert.equal((await plus.balance()).remainingSeconds, 0);
  assert.equal((await meter(db, {account: "a", period: "next"}).balance()).remainingSeconds, 18000);
  assert.equal((await wallet.balance()).remainingSeconds, 60);
});

test("daily ceiling includes concurrent holds and isolates sandbox from live accounts", async () => {
  const db = database();
  await meter(db, {period: "a", sandbox: true}).hold({audioMs: 18000000});
  await assert.rejects(meter(db, {period: "b", sandbox: true}).hold({audioMs: 18000000}), {status:429});
  await meter(db, {period: "c", sandbox: false}).hold({audioMs: 18000000});
});

test("refund blocks stale proofs, reversal preserves usage and ignores out-of-order events", async () => {
  const { applyNotification } = require("./meter");
  const db = database();
  const account = meter(db, { period: "paid" });
  await account.hold({audioMs: 12000});
  const refund = { period: "paid", changedAt: 1, revoked: true };
  await applyNotification(db, refund);
  await assert.rejects(account.hold({audioMs: 1}), {status: 402});
  await assert.rejects(account.balance(), {status: 402});
  await applyNotification(db, { ...refund, changedAt: 2, revoked: false });
  await account.hold({audioMs: 1000});
  await applyNotification(db, refund);
  assert.equal((await account.balance()).remainingSeconds, 17987);
});
