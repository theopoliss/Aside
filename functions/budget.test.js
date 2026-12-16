"use strict";

const { test } = require("node:test");
const assert = require("node:assert/strict");
const { reserve, usage, tokenCost } = require("./budget");

for (const [paid, seconds, textNano] of [[false, 300, 15_000_000], [true, 18_000, 600_000_000]]) {
  const name = paid ? "monthly" : "trial";
  const audioMs = seconds * 1000;

  test(name + " keeps exact millisecond balances and reports whole seconds", () => {
    assert.deepEqual(usage(undefined, paid), {
      remainingSeconds: seconds, limitSeconds: seconds, subscribed: paid, textRemaining: true,
    });
    const start = Object.freeze({ audioMs: 1 });
    const charge = Object.freeze({ audioMs: 999 });
    assert.equal(usage(start, paid).remainingSeconds, seconds - 1);
    const next = reserve(start, charge, paid);
    assert.deepEqual(next, { audioMs: 1000, textNano: 0 });
    assert.equal(usage(next, paid).remainingSeconds, seconds - 1);
    assert.equal(usage({ audioMs: audioMs + 1 }, paid).remainingSeconds, 0);
  });

  test(name + " accepts the last unit and rejects overages atomically", () => {
    const almost = Object.freeze({ audioMs: audioMs - 1, textNano: textNano - 1 });
    assert.throws(() => reserve(almost, { audioMs: 1, textNano: 2 }, paid), { status: 402 });
    assert.throws(() => reserve(almost, { audioMs: 2, textNano: 1 }, paid), { status: 402 });
    const full = reserve(almost, { audioMs: 1, textNano: 1 }, paid);
    assert.deepEqual(full, { audioMs, textNano });
    assert.deepEqual(usage(full, paid), {
      remainingSeconds: 0, limitSeconds: seconds, subscribed: paid, textRemaining: false,
    });
    assert.throws(() => reserve(full, { audioMs: 1 }, paid), { status: 402 });
    assert.throws(() => reserve(full, { textNano: 1 }, paid), { status: 402 });
  });

  test(name + " treats text and audio independently", () => {
    const audioOnly = reserve(undefined, { audioMs }, paid);
    assert.equal(usage(audioOnly, paid).textRemaining, true);
    const textOnly = reserve({}, { textNano }, paid);
    assert.equal(usage(textOnly, paid).remainingSeconds, seconds);
    assert.deepEqual(reserve(audioOnly, { textNano }, paid), reserve(textOnly, { audioMs }, paid));
  });
}

test("input, output and embedding tokens are billed in integer nanodollars", () => {
  assert.equal(tokenCost(0, 0), 0);
  assert.equal(tokenCost(11, 3), 2600);
  assert.equal(tokenCost(11, 0, true), 220);
  assert.equal(tokenCost(1_000_000, 1_000_000), 600_000_000);
  assert.equal(tokenCost(750_000, 0, true), 15_000_000);
  assert.throws(() => tokenCost(1, 1, true), RangeError);
  assert.throws(() => tokenCost(Number.MAX_SAFE_INTEGER, 0), RangeError);
});

test("malformed counters cannot create credit, bypass limits or coerce paid rates", () => {
  for (const invalid of [-1, 0.1, NaN, Infinity, "0", true, null, undefined, Number.MAX_SAFE_INTEGER + 1]) {
    assert.throws(() => reserve({ audioMs: 1 }, { audioMs: invalid }), RangeError);
    assert.throws(() => reserve({ textNano: invalid }, { audioMs: 1 }), RangeError);
    assert.throws(() => usage({ audioMs: invalid }), RangeError);
    assert.throws(() => tokenCost(invalid, 1), RangeError);
  }
  assert.throws(() => reserve({}, { audioSeconds: 12 }), TypeError);
  assert.throws(() => reserve({}, { audioMs: 1 }, "false"), TypeError);
  assert.throws(() => tokenCost(4, 0, "false"), TypeError);
  assert.throws(() => reserve({}, { textNano: Number.MAX_SAFE_INTEGER }), { status: 402 });
});
