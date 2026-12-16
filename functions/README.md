# Aside AI service

The iOS client uses HTTPS with Apple-signed app and subscription transactions. The function checks signatures with Apple’s library and the [Apple G2 and G3 roots](https://www.apple.com/certificateauthority/). It binds monthly allowance to a verified renewal and one-time usage to the purchase of the app. Local Xcode transactions cannot authorize this service. A real App Store app ID and sandbox account are required for integration testing.

## Local checks

Use Node.js 22 and a fresh dependency install. The test suite uses generated audio, in-memory counters and test payloads. It requires no credentials and makes no paid requests.

```sh
cd functions
npm ci
npm test
```

The server owns prompts, models, schemas and limits. Keep prompts.json aligned with Aside/Services/Prompts.swift when changing the expected response structure. Changes to pricing require updating budget.js, meter.js, the calculator and the offer together.

## Deployment

The dedicated project is [aside-voice-journal](https://console.firebase.google.com/project/aside-voice-journal/overview). The default Firestore database is on the free tier in us-central1. Client access is denied by the deployed rules. Never deploy these Firestore rules over another app. The function needs the [Blaze plan](https://firebase.google.com/docs/functions/get-started). Before enabling billing set a Google Cloud budget and billing alerts, and set a restricted OpenAI project budget and rate limits. Alerts alone do not stop charges.

1. In App Store Connect, create the app and monthly plan described in [the release checklist](../store/README.md). Save the numeric Apple ID in a local, ignored `functions/.env.<project-id>` as `APP_APPLE_ID=123456789` with the actual number in place of the example.
2. Verify the function service identity can read and write its collections. Restrict administrative and logging access.
3. From the repository root, run the following for the dedicated project. Enter the OpenAI project key only at the [Secret Manager prompt](https://firebase.google.com/docs/functions/config-env). Never put a key in the Xcode project, command line, source files or chat.

```sh
export ASIDE_PROJECT=aside-voice-journal
firebase functions:secrets:set OPENAI_API_KEY --project "$ASIDE_PROJECT"
firebase deploy --only firestore:rules,functions:aside --project "$ASIDE_PROJECT"
```

4. Set `ASIDE_API_BASE_URL` in Xcode to the returned HTTPS function URL, including the function name if present. No trailing endpoint such as /usage. Build a fresh archive. Confirm the resolved URL in Info.plist before upload.
5. In App Store Connect, [configure both notification URLs for V2](https://developer.apple.com/help/app-store-connect/configure-in-app-purchase-settings/enter-server-urls-for-app-store-server-notifications/). Append `/apple/notifications` to the service URL. Test delivery for both environments.
6. In TestFlight, verify that GET /usage rejects missing or forged proofs and returns a persistent balance with a real Apple account. Then test audio, structured summaries, streaming answers, expiry and renewals. Use synthetic content and compare server-counter deltas with actual invoices. Review log retention, CPU, memory, cold starts, provider timeouts and Firestore contention.

## Operational limits

- The monthly text limit is independent of audio. Reservations include output ceilings (reasoning included), input byte bounds and a safety margin. Responses and embeddings settle against actual token counts. The service constructs WAV audio from mono PCM and meters milliseconds. Silent chunks skipped on the phone are free. Transcribing again can consume minutes again.
- An interrupted upload can consume minutes for successful chunks and indeterminate requests. Prevent duplicate charges on ambiguous retries before scaling. A partially used allowance does not affect playback. Client preflight is an estimate. Concurrent uploads are guarded individually on the server.
- Estimated daily AI ceilings are $20 production and $2 sandbox. These are shared limits, not cloud billing limits. Adjust with demand. Protect the public endpoint with additional traffic controls and app attestation before broader distribution. The single aggregate document is suitable only for a limited launch.
- Apple verification checks reported revocations, dates, environment, bundle, product and purchase identity. Signed refund, reversal and revocation notifications update the affected allowance, ignoring stale events. A proof can be replayed within the same allowance until expiry or delivery of the revocation. Verify real notification delivery and reconcile missed events before launch. Do not enable Family Sharing, grace periods or alternate products without updating verification.
- For emergencies disable the function or revoke the provider secret and verify the service refuses requests. Local recording and playback remain available. The service uses pseudonymous usage documents, with no content cache or journal request logging in application code.
