# Aside 1.0 · App Store submission

Use this draft for the first iPhone release. See [the pricing model](economics.md), [service setup](../functions/README.md) and [audit findings](audit.md). The entries below are proposed values, pending availability in [App Store Connect](https://appstoreconnect.apple.com/). Check the release build and live service against the copy before submission.

## App record

In **Apps → + → New App**, select the existing explicit app ID or register it with the paid developer team first. Check for an existing app record before creating one. The [SKU is permanent](https://developer.apple.com/help/app-store-connect/reference/app-information/app-and-compliance-information/) once saved.

| Field | Value |
| --- | --- |
| Platform and primary language | iOS · English (U.S.) |
| Name | Aside – Voice Journal |
| Subtitle | Find moments in your own words |
| Bundle ID | `com.theoluo.journal` |
| Embedded Live Activity extension | `com.theoluo.journal.recording` · sign with the same team, no separate store listing |
| SKU | `ASIDE-IOS-001` |
| Version | 1.0 · iPhone, iOS 18.0 or later |
| Categories | Lifestyle · Productivity |
| App price | Free · public App Store distribution |
| License | Apple standard EULA |
| Privacy policy URL | https://github.com/theopoliss/Aside/blob/main/docs/privacy.md |
| Support URL | https://github.com/theopoliss/Aside/blob/main/docs/support.md |
| Release | Manual after approval, so the service can be checked before launch |

Enter the copyright year and confirmed rights holder, without a © symbol. Leave Marketing URL blank unless there is a public product page. Omit What’s New for the first version. Enter the reviewer contact’s full name, monitored email and phone with country code directly in App Store Connect. Leave **Sign-in required** unchecked. See [Apple’s version fields](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/).

## Store listing

### Promotional text

Record a thought on a walk. Later, ask what you said about it and jump back to the recording. Try 5 minutes of optional AI processing for free.

### Keywords

```text
diary,recorder,reflection,transcript,memories,notes,log,thoughts,audio,playback,highlights,summary
```

### Description

```text
What was that idea you had on the walk home?

With Aside, you can talk through your day, put your phone in your pocket and keep recording. Later, listen back in your own voice or ask a question about the things you’ve recorded.

Keep a voice journal
• Tap New entry and start talking. Pause, resume or finish from the Lock Screen.
• Browse entries by date and listen while you use other apps.
• Import recordings from Files or share them from Voice Memos.
• Record and listen offline, with no sign-up or time limit from Aside. Your journal lives on your iPhone, so available storage matters.

Find a moment again
• Turn on optional AI processing for transcripts, summaries and highlights. Tap a highlight to hear that part of the recording.
• Open Themes to see ideas you keep returning to.
• Ask a question like “What did I want to try on my next walk?” Open the entries cited in a reply to hear what you said.

You choose what to share
AI features require an internet connection and your permission. When enabled, Aside sends new recordings and imports, relevant journal text and questions through its service on Google Firebase to OpenAI for processing. You can turn this off in Settings. Check AI results against your recordings.

Free and Aside Plus
Get a one-time allowance of 5 minutes of AI audio processing for free. No subscription starts automatically. Aside Plus includes 300 minutes of AI audio processing per monthly billing period. Unused minutes do not roll over. Both plans have a separate fair-use limit for AI text features, including summaries and Ask. Local recording and playback remain free even if you reach a limit.

Aside Plus renews monthly until canceled. The App Store shows your local price before purchase. Manage or cancel in your Apple Account subscriptions.

Privacy policy
https://github.com/theopoliss/Aside/blob/main/docs/privacy.md

Terms of Use
https://www.apple.com/legal/internet-services/itunes/dev/stdeula/
```

### Screenshots

Upload [1320 × 2868](screenshots/1320x2868/) and [1206 × 2622](screenshots/1206x2622/) to the matching large and medium Dynamic Island iPhone slots, respectively. Use filename order in each set. These are iOS 18.5 captures with fictional journal content. Check them against the shipping UI. Leave the optional app preview empty. The 4K launch film does not meet [Apple’s preview specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/app-preview-specifications/).

## Aside Plus setup

1. The Account Holder needs an active [Paid Apps Agreement](https://developer.apple.com/help/app-store-connect/manage-agreements/sign-and-update-agreements/) and completed tax and banking details. In **Pricing and Availability**, keep the app itself free. Select countries where the developer and AI service can support customers.
2. Under **Monetization → Subscriptions**, create the [subscription group and product](https://developer.apple.com/help/app-store-connect/manage-subscriptions/offer-auto-renewable-subscriptions/) below. [Aside.storekit](Aside.storekit) is local test data. It does not create a product, set a live price or produce Apple-signed sandbox purchases.
3. In **Subscription Prices**, choose United States and **USD 4.99 per month**. Check [localized prices](https://developer.apple.com/help/app-store-connect/manage-subscriptions/manage-pricing-for-auto-renewable-subscriptions/) and product availability in each selected storefront. The five free minutes come from Aside’s service. Leave StoreKit introductory offers and Family Sharing off.
4. Add English (U.S.) localizations for both group and product. Attach a separate [review screenshot](https://developer.apple.com/help/app-store-connect/reference/in-app-purchases-and-subscriptions/in-app-purchase-information/) of the unsubscribed **Journal → Settings** offer with the real localized price, monthly period and benefits visible. See [screenshot sizes](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/). This image is for Apple only.
5. When the subscription is **Ready to Submit**, select it under **In-App Purchases and Subscriptions** on version 1.0. Apple reviews the [first subscription with the app version](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-in-app-purchase/).

| Subscription field | Value |
| --- | --- |
| Group reference and display name | Aside Plus |
| Reference and display name | Aside Plus Monthly |
| Product ID | `com.theoluo.journal.plus.monthly` |
| Type and duration | Auto-renewable · 1 month · level 1 |
| Description | 300 AI audio minutes per month. |

### Subscription review notes

```text
Open Journal → Settings, turn on AI processing, tap Allow and wait for the allowance to load. Under Aside Plus, tap Subscribe and use the App Store sandbox. It provides 300 AI audio minutes per subscription period and a separate fair-use allowance for text processing. Restore Purchases is in Settings. AI permission is required before subscribing. Turning it off does not cancel the subscription.
```

## App Review notes

```text
Aside is a voice journal for iPhone. No Aside account, login, API key or demo credentials are needed. Please use fictional material.

1. Open Journal, tap New entry and allow microphone access. Speak for several seconds. Try Pause and Resume, tap Save and play the saved entry. Local recording, import and playback work without AI or a purchase. To import an audio file, use Journal → Settings → Import → Choose Files.

2. The background audio mode keeps user-initiated recording and playback running when you switch apps or lock the phone. With Live Activities enabled, try pausing, resuming and finishing a recording from the Lock Screen or expanded Dynamic Island on supported devices.

3. To test AI, connect to the internet. In Journal → Settings, turn on AI processing, read the disclosure and tap Allow. New recordings and imports are processed automatically while enabled. The service uses Google Firebase and OpenAI. Earlier local recordings stay local unless you explicitly request processing.

4. Record a new entry such as “I walked to the lake before breakfast. On my next walk I want to bring a sketchbook and draw the bridge.” Save and wait for processing. Open the transcript and summary, then check Themes. After indexing finishes, open Ask and enter “What did I want to bring on my next walk?” Open a cited entry to listen. Results can vary.

5. Each app purchase has a one-time free allowance of 5 AI audio minutes. It does not start a subscription. In Journal → Settings, use the sandbox to purchase Aside Plus Monthly if the allowance has been used, or to test the upgrade. Plus includes 300 AI audio minutes each monthly subscription period. Separate fair-use limits apply to AI text processing. Restore Purchases is in Settings. Turning off AI stops future processing and leaves local recording and playback available.
```

## Release checklist

### Before archiving

- [ ] Confirm the account, app IDs, agreements, territories, product and price above. Complete the [age rating questionnaire](https://developer.apple.com/help/app-store-connect/manage-app-information/set-an-app-age-rating/) for the actual experience, including generated answers. Confirm rights to app content and fonts, any required regional declarations, and the rights holder. Review [encryption and export questions](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance/) for the final binary.
- [ ] Add a monitored direct support contact, such as an email address, to [Support](../docs/support.md) and provide a private route for [privacy requests](../docs/privacy.md). GitHub Issues is public. Open the two published links signed out on iPhone. If the repository is private, host public copies and replace the URLs in the app and store metadata. Check [Apple’s Support URL field](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/).
- [ ] Deploy the Firebase service with its server-only OpenAI credential, Firestore access rules and `APP_APPLE_ID` set to the numeric Apple ID from App Information. Verify billing, allowed models, usage limits, log redaction and alerts. Keep the service available to Apple throughout review. Configure App Store Server Notifications V2 for both environments at the service URL plus `/apple/notifications`. Test sandbox and production verification paths separately.
- [ ] Set the **Release** build setting `ASIDE_API_BASE_URL` to the deployed HTTPS function root. The app appends paths such as `usage`. Never embed a provider key in the app. An empty URL disables AI and purchases.
- [ ] Run unit, UI and backend tests. Archive the **Aside** scheme in Release for a generic iOS device with a [supported Xcode and iOS SDK](https://developer.apple.com/news/upcoming-requirements/). Verify app and embedded extension signatures and matching version and build numbers. Use a fresh build number for each new upload. Confirm the archived app contains the expected `AsideAPIBaseURL`, microphone purpose string, icons, `PrivacyInfo.xcprivacy` and embedded recording extension. Validate in Organizer.

### Privacy answers

- [ ] Reconcile the archive’s privacy report, the [manifest](../Aside/PrivacyInfo.xcprivacy), the policy and the deployed service under [Apple’s privacy definitions](https://developer.apple.com/app-store/app-privacy-details/). The current starting point is **Data collected → Yes**, **Tracking → No**. Select **App Functionality** and **Linked to the User** for **User ID** (pseudonymous transaction identifiers), **Purchase History** (plan and period), **Product Interaction** (usage counters) and **Other User Content** (journal text and Ask content). Confirm each answer before publishing.
- [ ] Check actual infrastructure and processor retention. If any party retains recordings beyond real-time processing, declare **Audio Data** and update the manifest and policy. Check logs for identifiers, diagnostics and other retained data. Verify no journal content is sent before opt-in and that declining or revoking permission leaves local journaling usable. Review [Apple’s explicit permission rule for third-party AI](https://developer.apple.com/app-store/review/guidelines/#privacy).

### TestFlight and submission

- [ ] Upload from Organizer to App Store Connect. On a clean TestFlight install, run both sets of review notes above with fictional entries. Check offline recording, import, background playback, Live Activity controls, deletion, permission denial and recovery. Ensure older local entries stay local until explicitly selected.
- [ ] Test the five-minute allowance, AI text limit, insufficient minutes, retranscription and provider failures. Confirm the effective limits match the offer, including what happens to unspent audio minutes when text runs out. Verify recorded audio remains playable after errors.
- [ ] With the real product in Apple’s sandbox, test purchase, renewal, expiration, cancellation, refund, Restore Purchases and a second device on the same Apple Account. Check the 300-minute balance, period reset and inability to reset free usage by reinstalling. Confirm [the subscription screen](https://developer.apple.com/app-store/subscriptions/) displays the localized total per month, benefits, limits, renewal terms and working privacy and Terms of Use links.
- [ ] Complete the store listing, screenshots, contact, privacy answers and separate subscription review screenshot. Select the processed build and first subscription on version 1.0. Use **Add for Review**, verify both items, then [**Submit for Review**](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-app/). After approval, check production service health and release manually.
