# Aside 1.0 release audit

December 15, 2026 · iOS 18+ · build 1 · [release checklist](README.md)

## Findings and changes

| Area | Finding and action |
| --- | --- |
| Audio safety | Very short recordings could be discarded on Save. They now stay local. Storage errors show recovery guidance. Import confirms each save before removing its Inbox copy. |
| AI consent | Replaced personal API key and model fields with explicit, revocable consent. New recordings and imports check consent at start and completion. Older local entries need an explicit action. No provider key in the binary. Existing development keys in Keychain are no longer read. |
| Processing | Preserve the previous transcript on failed retranscription. Saving and playback do not require a subscription. A failed summary leaves the transcript available. Logs mark processing errors private. |
| Privacy | Added required-reason declarations and draft data categories to the packaged manifest. [Policy](../docs/privacy.md) and [support](../docs/support.md) cover journal storage, sharing with AI providers and usage counters. Review against actual service logs and provide a private support channel. |
| Subscriptions | StoreKit 2 loads the localized monthly offer and supports restore and management. The server verifies Apple-signed identity, period and product. Refund notifications can disable a previously signed proof. No live purchase or signed renewal has been confirmed. |
| Cost | Added independent server limits on audio, combined text and embeddings, plus daily caps. The server controls prompts, models, schema, tools and output limits. See [unit economics](economics.md). |
| Release materials | Two sets of five iPhone screenshots with fictional entries, metadata, review instructions and a local purchase catalog are in this directory. The marketing video is omitted from App Store uploads. |

## Verification

- Simulator on iOS 18.5 ran the local pipeline and persistence tests, synthetic audio and import tests, StoreKit purchase and expiry, and ten UI tests across Journal, Themes, Ask, navigation, deletion, search, plans and privacy. This pass excluded the live microphone UI test.
- The paired iPhone 18 Pro passed Settings and privacy navigation in the isolated sample journal. The previous development build was reinstalled so its AI still works during service setup.
- Node 22 tests exercised Apple proof rejection, mocked verified claims, renewals, quota reservation, pricing, provider request construction, refund ordering and daily caps. No real journals, live Apple receipts or paid model requests were used.
- Release archive built with matching app and Live Activity versions, the microphone prompt and the privacy manifest. The test archive has no service URL. Distribution export failed with No Accounts and missing App Store profiles for both bundle IDs. Rebuild after configuration.
- Firestore default database created on the free tier in us-central1. Deny-all client rules were deployed and an unauthenticated read returned HTTP 403. No paid service deployment.

## Open release risks

- Resolve distribution signing, Apple agreements, subscription metadata and private support contact. Confirm privacy, export, age rating, tax and rights-holder answers. The developer must approve these declarations.
- Set up billing, credentials, HTTPS service URL and Apple notification endpoints. Run TestFlight purchase, refund, reinstallation, background audio and opt-in checks before releasing. Confirm all three models are available to the project and compare token usage with invoices.
- A failure after some audio chunks are processed may cost minutes again on retry. Reconcile interrupted uploads and test concurrent imports near quota. A burst could also exhaust the shared daily allowance. Test load, attestation and abuse protections, inventory log retention and monitor service costs.
- The audit covers inspected code and listed tests. It cannot establish production uptime, answer quality, profit or App Review acceptance.
