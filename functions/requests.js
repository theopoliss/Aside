"use strict";

const prompts = require("./prompts.json");
const { tokenCost } = require("./budget");

function requireValid(ok) {
  if (!ok) throw Object.assign(new Error("This request is invalid or too large."), { status: 400 });
}

// Input is headerless mono signed PCM16, little endian. No client-supplied
// durations or compressed audio headers are trusted for billing.
function audioRequest(pcm, rate) {
  requireValid(Number.isInteger(rate) && rate >= 8000 && rate <= 96000 &&
    Buffer.isBuffer(pcm) && pcm.length >= rate / 5 && pcm.length % 2 === 0 && pcm.length <= rate * 120);
  const h = Buffer.alloc(44);
  h.write("RIFF");
  h.writeUInt32LE(36 + pcm.length, 4);
  h.write("WAVEfmt ", 8);
  h.writeUInt32LE(16, 16);
  h.writeUInt16LE(1, 20);
  h.writeUInt16LE(1, 22);
  h.writeUInt32LE(rate, 24);
  h.writeUInt32LE(rate * 2, 28);
  h.writeUInt16LE(2, 32);
  h.writeUInt16LE(16, 34);
  h.write("data", 36);
  h.writeUInt32LE(pcm.length, 40);
  const body = new FormData();
  body.set("model", "gpt-transcribe");
  body.set("response_format", "json");
  body.set("file", new Blob([h, pcm], { type: "audio/wav" }), "chunk.wav");
  return { body, charge: { audioMs: Math.ceil(pcm.length * 500 / rate) } };
}

function textRequest(path, data) {
  const input = data?.input;
  requireValid(Array.isArray(input) && input.length > 0);
  const embedding = path === "/embeddings";
  let payload;
  if (embedding) {
    requireValid(input.length <= 128 && input.every(s => typeof s === "string" && s.length && s.length <= 12000));
    payload = { model: "text-embedding-3-small", dimensions: 512, input };
  } else {
    const ask = data.stream === true;
    const analysis = !ask && data.text?.format?.name === "entry_analysis";
    requireValid(path === "/responses" && input.length % 2 === 0 && input.length <= (ask ? 10 : 2) &&
      input.every((m, i) => typeof m?.content === "string" &&
        m.role === (i === 0 ? "system" : i % 2 ? "user" : "assistant")));
    const system = ask ? prompts.ask : analysis ? prompts.analysis : prompts.themeSummary;
    payload = {
      model: "gpt-6-luna", store: false, reasoning: { effort: "low" },
      input: [{ role: "system", content: system }, ...input.slice(1).map(({ role, content }) => ({ role, content }))],
      max_output_tokens: analysis ? 2400 : ask ? 1800 : 1200, stream: ask,
    };
    if (analysis) payload.text = { format: {
      name: "entry_analysis", type: "json_schema", schema: prompts.analysisSchema, strict: true,
    }};
  }
  const body = JSON.stringify(payload);
  const size = Buffer.byteLength(body);
  requireValid(size <= 262144);
  // Reserve at most one token per byte plus message overhead, then settle
  // against provider usage. output_tokens already includes reasoning tokens.
  const textNano = tokenCost(size + 1024, payload.max_output_tokens || 0, embedding);
  return { body, charge: { textNano }, stream: !!payload.stream, embedding };
}

function actualCost(job, usage) {
  if (!usage) return job.charge.textNano;
  if (job.embedding) return tokenCost(usage.prompt_tokens, 0, true);
  if (!Number.isSafeInteger(usage.output_tokens)) return job.charge.textNano;
  return tokenCost(usage.input_tokens, usage.output_tokens);
}

module.exports = { audioRequest, textRequest, actualCost };
