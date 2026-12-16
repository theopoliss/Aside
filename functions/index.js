"use strict";

const { onRequest } = require("firebase-functions/v2/https");
const { defineSecret } = require("firebase-functions/params");
const { initializeApp } = require("firebase-admin/app");
const { getFirestore } = require("firebase-admin/firestore");
const { verifyApple, verifyNotification } = require("./apple");
const { meter, applyNotification } = require("./meter");
const { audioRequest, textRequest, actualCost } = require("./requests");

initializeApp();
const apiKey = defineSecret("OPENAI_API_KEY");

async function streamReply(upstream, res) {
  res.set("Content-Type", "text/event-stream");
  let buffer = "";
  let usage;
  let complete = false;
  for await (const chunk of upstream.body.pipeThrough(new TextDecoderStream())) {
    buffer += chunk;
    const lines = buffer.split("\n");
    buffer = lines.pop();
    for (const line of lines) {
      if (!line.startsWith("data:") || line.slice(5).trim() === "[DONE]") continue;
      const event = JSON.parse(line.slice(5));
      if (event.type === "response.output_text.delta") {
        res.write("data: " + JSON.stringify({ type: event.type, delta: event.delta }) + "\n\n");
      }
      if (event.type === "response.completed") {
        complete = true;
        usage = event.response.usage;
      }
    }
  }
  if (!complete) throw new Error("Incomplete response.");
  return usage;
}

exports.aside = onRequest({
  region: "us-central1", secrets: [apiKey], timeoutSeconds: 240, memory: "512MiB",
  maxInstances: 3, concurrency: 8, invoker: "public",
}, async (req, res) => {
  res.set("Cache-Control", "no-store");
  const fail = (status, message) => res.status(status).json({ error: { message } });
  if (req.path === "/apple/notifications" && req.method === "POST") {
    try {
      const update = await verifyNotification(req.body?.signedPayload);
      if (update) await applyNotification(getFirestore(), update);
      return res.sendStatus(200);
    } catch {
      // A non-success response lets Apple retry transient verification failures.
      return res.sendStatus(503);
    }
  }
  const read = req.path === "/usage" && req.method === "GET";
  if (!read && (req.method !== "POST" ||
      !["/audio/transcriptions", "/responses", "/embeddings"].includes(req.path))) {
    return fail(404, "Unknown request.");
  }
  let identity;
  try {
    identity = await verifyApple(req.get("X-Aside-App"), req.get("X-Aside-Subscription"));
  } catch {
    return fail(401, "Couldn’t verify your App Store purchase. Try Restore Purchases.");
  }
  try {
    const wallet = meter(getFirestore(), identity);
    if (read) return res.json(await wallet.balance());
    const audio = req.path === "/audio/transcriptions";
    if (!audio && req.rawBody.length > 300000) return fail(413, "This entry is too long to process.");
    const job = audio ? audioRequest(req.rawBody, Number(req.get("X-Aside-Sample-Rate")))
      : textRequest(req.path, req.body);
    const headers = { Authorization: "Bearer " + apiKey.value() };
    if (!audio) headers["Content-Type"] = "application/json";
    const settle = await wallet.hold(job.charge);
    const upstream = await fetch("https://api.openai.com/v1" + req.path, {
      method: "POST", headers, body: job.body, redirect: "error", signal: AbortSignal.timeout(105000),
    });
    if (!upstream.ok) {
      if (upstream.status >= 400 && upstream.status < 500) await settle(0);
      await upstream.body?.cancel();
      return fail(502, "AI processing is temporarily unavailable. Please try again later.");
    }
    if (job.stream) {
      const usage = await streamReply(upstream, res);
      await settle(actualCost(job, usage));
      return res.end();
    }
    const data = await upstream.json();
    if (audio) return res.json({ text: data.text });
    await settle(actualCost(job, data.usage));
    if (job.embedding) return res.json({ data: data.data });
    return res.json({ status: data.status, output: data.output, incomplete_details: data.incomplete_details });
  } catch (error) {
    // No provider errors, headers, identifiers, request bodies, or journal logs.
    if (res.headersSent) return res.end('data: {"type":"error","message":"The answer was interrupted."}\n\n');
    if ([400, 402, 429].includes(error.status)) return fail(error.status, error.message);
    return fail(503, "AI processing is temporarily unavailable. Please try again later.");
  }
});
