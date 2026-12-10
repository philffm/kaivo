# App Store readiness (iOS)

State 2026-11-25. Guideline references are to Apple's
[App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) (page dated 16 Oct 2026). Sections 5.x
and the screenshot sizes were only read as a summary: check them on the live pages before submitting. This is a working
checklist, not legal advice.

**The app is not ready to submit yet.** The open points are below.

## State 2026-11-30

* TestFlight: 2.2.58 (20258.2611302107), extension named "Kaivou Beta". China mainland stays left out of availability.
* Fixed for review: the store build showed a donation request with a link while writing a summary into a page (3.1.1);
  the iOS manifest asked for `file:///*` (4.4.2). Both need a new upload.
* `App/PrivacyInfo.xcprivacy` now also declares file timestamps (a folder picked in Files).
* Drafts to confirm: `store/review-notes.md`, `store/app-privacy.md`.
* Screenshots: iPhone 6.9" re-shot in English and German (not uploaded). Missing: the other six languages and iPad 13".
  Apple's page (read as a summary) requires iPad 13" and a large iPhone size; foldable sizes from April 2027.
* Decisions open: test access for the reviewer; app privacy answers.

## State 2026-12-01

* External TestFlight group added (owner). "Sign-in required" stays unticked; texts in `store/review-notes.md`.
* `store/descriptions.json` rebuilt: Support Pass paragraph and the links to the terms and the privacy policy in all 28
  texts. **Not entered yet** (the texts in App Store Connect are those of 26 Nov).
* Subscription review screenshot: `videos/out/store-subscriptions/review-screenshot.png` (not uploaded).
* Server: `/v1/webhooks/appstore` answers. Open: enter it in App Store Connect, Paid Apps agreement,
  `APPLE_SANDBOX_OPEN=true` for the review, confirm `store/app-privacy.md`.

## Blockers

| # | Guideline | State 2026-11-26 | What is left |
| --- | --- | --- | --- |
| 1 | 2.1 | Done: what Safari saves arrives in the app (seen on a device). | Two-way sync later. |
| 2 | 3.1.1, 4.4 | Done: the iOS extension shows no prices, checkout, donation or license key field (`modules/storeBuild.js`, test294); the pass is sold in the app (see Money). | A pass bought elsewhere is honoured (3.1.3(b)). |
| 3 | 5.1.2(i) | Done: the extension (iOS build) and the app name the recipient and ask before the first request to a host on the internet; the local network needs no yes; withdraw under Models & API (extension) and Model (app). test295, ConsentTests. | The privacy policy already names byPhil Cloud, OpenRouter and the model provider (`plugin/src/privacy.md`); check the web copy before submitting. Desktop and Android do not ask. |
| 4 | 5.1.1(v) | Done: the app deletes the account (Settings > Account and Support Pass > Delete account); the extension too. | Apple subscriptions are cancelled by the buyer; the app says so. |
| 5 | Developer Program | Active since 2026-11-26 (Individual, team `BZKS624HDA`; renews 2027-11-27). App record "Kaivou: Save & Read Later" (until 2026-11-27 "Kaivou: Read Later & AI Summary"), bundle ID `eu.byphil.kaivo`, SKU `kaivo-ios`. First TestFlight build 2.2.57 (20257) uploaded 2026-11-26, from uncommitted files on top of `3c4983b7`. Later uploads: `scripts/upload-testflight.sh`; 2.2.57 (20257.2611271404) on 2026-11-27 with the reader's Appearance sheet; latest 2.2.57 (20257.2611271948) the same day, with the library in the extension's format and the Sync screen (fetch only). | EU trader status entered (Hamburg service address, public phone and info@byphil.eu); e-mail verified, supporting documents to be uploaded by the owner. Trader details: Hamburg service address from philwornath.com/legal as the public address (phone and e-mail open; proof such as a bill; the membership address stays). A change of the member name to the full legal name is requested. |

Review notes: `store/review-notes.md`.

## Before submission

* [ ] 2.3.3 Screenshots show the app in use: the drafts in `videos/out/store-ios/` use **sample data**. Recapture once real
      features back every screen. Have the translations checked by native speakers (`needs_review` in the string catalog).
* [ ] 2.3.7 / 2.3.10 Listing texts and screenshots: no prices, no names of other mobile platforms (the existing
      `store-listing/` texts mention them).
* [ ] 2.3.1 Review notes: describe the Safari extension, how to switch it on, and give a test provider key or account.
* [ ] 2.1(b) In-app purchases complete and visible to the reviewer.
* [ ] 5.1.1(i) Privacy policy link in App Store Connect and in the app (the app links `kaivou.byphil.eu/privacy.html`;
      check that it covers the iOS app).
* [ ] App privacy answers and `App/PrivacyInfo.xcprivacy`: list what app **and** extension collect (account e-mail, usage
      data, page content sent to AI providers). Only the UserDefaults reason is declared so far.
* [ ] Export compliance: `ITSAppUsesNonExemptEncryption` is `false` in `project.yml`. The extension encrypts sync data with
      the system's WebCrypto; confirm that this counts as exempt.
* [x] 4.4.2 Website access: `file:///*` removed on iOS (2026-11-30); `<all_urls>` is justified in `store/review-notes.md`.
* [ ] 2.5.2 No downloaded code (none found outside the bundled libraries).
* [x] Bundle id decided (`Config/Base.xcconfig`).
* [ ] App Store Small Business Program enrolled **before** selling (15 % instead of 26 % in the EU).
* [ ] Ukrainian, Arabic and Finnish listings: supported by App Store Connect (summary).

## Store listing

Entered on 2026-11-26 for version 1.0 (draft): name, subtitle and keywords in 28 languages, as listed in
<https://claude.ai/artifact/2VNE8SCcNvQMmkfujCNyap> (read back and compared). "Touch your knowledge" goes on the first
screenshot. Changed on 2026-11-27 for en-US, en-GB and en-AU (read back): name "Kaivou: Save & Read Later", subtitle
"AI summaries, highlights, RSS", and new keywords in en-US and en-GB with "pkm" and "knowledge". The other 25 languages
keep their texts. Before submitting:

* [ ] Descriptions for all 28 languages are drafted in `store/descriptions.json` (`store/build.py` writes it; the twelve
      languages without an app interface say so). Entered in App Store Connect on 2026-11-26 and read back; native speakers
      have not checked them.
* [ ] Screenshots (or the English ones as fallback).
* [ ] Native speakers check names, subtitles and keywords outside German and English.
* [ ] `pdf` is a keyword: PDF summaries are not yet tested on an iPhone.
* [x] Availability: 174 countries and regions, China mainland left out (2026-11-26). TestFlight: internal group "Team".
* [ ] Set the version number in App Store Connect to the version of the build to be released (it says 1.0).

## What does not work on iOS (extension features)

From reading the code; **not yet tested on a device**.

| Feature | On iOS | Instead |
| --- | --- | --- |
| Right-click / context menu | no | popup, selection button |
| Keyboard shortcuts (iPhone) | no | – |
| Notifications from the extension | no | native notifications from the app (later) |
| Side panel | Chrome only | in-page sidebar |
| Background work (feed polling, timers, scheduled recap, sync) | unreliable: the background page is suspended | run it in the app with background refresh |
| Read aloud / podcast after closing the popup | likely stops | native player in the app |
| Folder sync and Syncthing (`showDirectoryPicker`) | no | S3 / WebDAV (Nextcloud); later a folder in the Files app, natively |
| Browser bookmarks, "search the web" | Safari lacks the APIs | – |
| Built-in browser AI (Chrome, Firefox) | no | own key or byPhil Cloud; later Apple's on-device models from the app |
| Ollama on `localhost` | no: the phone has no local server | address of a computer on the network (needs testing) |
| MCP (AI apps reading the library) | no relay can run on the phone | desktop only |
| LocalSend | doubtful (direct network transfer) | share sheet |
| Local files (`file://`) | no | open files in the app (later) |

## Money

The Support Pass is sold in the app as an auto-renewable subscription (decided 2026-11-26, built 2026-11-30):
`eu.byphil.kaivo.pass.monthly` and `.yearly`, group "Support Pass", App Store Connect app id 6839679082, grace period
16 days. The extension still sells nothing.

* App: `App/Account` (e-mail code sign-in, session in the Keychain, account deletion), `App/Pass` (StoreKit 2; a
  purchase carries the account as appAccountToken, is handed to byPhil and finished only once the service answered for
  good; restore), Kaivou Cloud under Settings > Sync.
* Local testing: `Tests/Kaivo.storekit` (used by the unit tests and when run from Xcode).
* Server (byphilapi, `docs/APPLE.md`, `docs/CLOUD.md`): verifies Apple's signature, one pass for Stripe and Apple,
  sandbox purchases for `BILLING_TESTERS` only, or for everyone while `APPLE_SANDBOX_OPEN=true` (during the review).
* Sign in with Apple beside the e-mail code (`App/Account/AppleSignIn.swift`; byphilapi `POST /v1/auth/apple`).
* Open before submission: Paid Apps agreement and banking; deploy with `APPLE_APP_ID` and `CLOUD_S3_*`; notification
  address (version 2, production and sandbox) `https://api.byphil.eu/v1/webhooks/appstore`; review screenshot of the
  purchase screen on each subscription; the Sign in with Apple key in the server's `.env`; privacy policy.
