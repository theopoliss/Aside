# Aside privacy policy

Effective December 15, 2026

**You can record, import, and play entries on your iPhone without enabling AI.** When you give permission for AI processing, your phone sends selected journal data to Aside’s service, which uses Google Firebase and OpenAI. You do not need an Aside account or a personal OpenAI API key.

## On your iPhone

Aside asks for microphone access to record entries. Recording can continue when you switch apps or lock your phone. You can change microphone access in iPhone Settings. When you import audio, Aside reads the files or folders you select, uses recording or file dates to date the entries, and saves its own copy.

Aside stores your journal on your device. This includes recordings, dates, durations, waveforms, titles, transcripts, summaries, highlights, themes, search indexes, and Ask conversations. Depending on your settings, [device backups can include app data](https://support.apple.com/en-us/108770). Aside does not offer cloud journal sync.

The Lock Screen and Dynamic Island can show recording status, duration, and audio levels. During playback, iOS can show the entry title and playback controls. If you choose **Share Recording**, the app or person you select receives a copy.

## Optional AI processing

Microphone access, a subscription, and permission to share journal data for AI are separate choices. You can enable or disable AI processing in **Journal → Settings**. Enabling it does not automatically upload older recordings you kept local. While enabled, new recordings and imports can be processed automatically, including in the background. You can also request processing of an older entry.

Aside’s service runs on Google’s Cloud Functions for Firebase. It receives requests over HTTPS and sends the content needed for each AI task to OpenAI. Results return to your device. These requests may include sensitive information you recorded, imported, or typed.

| Feature | Content sent for processing |
| --- | --- |
| Transcription | Audio from the recording or import, sometimes in shorter pieces. |
| Titles, summaries, highlights, and themes | Transcripts, recording dates and times, theme names and descriptions, and titles, dates, and summaries from related entries. |
| Finding relevant passages | Transcript excerpts, titles, dates, and questions. OpenAI returns numeric representations that Aside compares on your device. |
| Ask | Your question, recent questions and answers, relevant excerpts, and titles, dates, and summaries of matching or recent entries. An answer may cite fewer entries than were sent for context. |

## Purchases and usage records

[Apple handles App Store purchases](https://www.apple.com/legal/privacy/data/en/app-store/). Aside does not receive your payment card information. To verify access to AI and measure usage, Aside’s service receives Apple-signed app and subscription transaction information. This can include transaction identifiers, product, purchase dates, and subscription status.

The service stores hashed transaction identifiers and usage counters in Google Cloud Firestore. The hashes let the service recognize the same app purchase and subscription period across requests, including after reinstallation. They are pseudonymous identifiers. We use them to apply the one-time free allowance, enforce monthly limits, and prevent abuse. We do not sell your information or use it for advertising or cross-app tracking.

## Retention and controls

- **Journal data.** Your local journal remains in the app until you delete items or delete the app. Deleting an entry removes that entry and its recording from the journal. It does not erase original imports, shared copies, or existing backups. Review themes and saved Ask conversations separately, since they may still contain information from the entry.
- **Aside’s service.** We process journal content in transit without saving a server-side journal. We retain usage records as needed to enforce allowances and prevent abuse. The record of one-time free usage can persist after cancellation or deletion of the app. Hosting infrastructure may retain operational logs, such as network addresses, request times, and status codes. See [Google’s Firebase privacy and security information](https://firebase.google.com/support/privacy).
- **OpenAI.** OpenAI says it does not train on API inputs or outputs by default. Aside requests that OpenAI not store Responses API results for later retrieval. OpenAI lists no abuse monitoring or application state retention for its audio transcription endpoint. For text responses and search embeddings, abuse monitoring logs may include content for up to 30 days by default, with exceptions for legal or safety needs. See [OpenAI’s API data controls](https://developers.openai.com/api/docs/guides/your-data).
- **Withdraw permission.** Turn off AI processing in Aside’s Settings to stop future AI requests. This cannot recall data already sent. Deleting the app or disabling AI does not cancel a subscription. You can [manage subscriptions through Apple](https://support.apple.com/en-us/118428).

## Contact

For privacy questions or requests about service records, [contact the developer through GitHub Issues](https://github.com/theopoliss/Aside/issues). **Issues are public.** Ask for a private follow-up without posting journal content, receipts, transaction identifiers, contact details, or other sensitive information.

[Aside support](support.md)
