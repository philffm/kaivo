# App Review notes (draft, 2026-11-30)

Paste the English text below into App Store Connect, version page, "App Review Information". Fill in the two marks first.
Nothing here has been entered yet.

---

Kaivo is a reading app with a Safari web extension.

**No account is needed** to save, read, highlight, follow feeds or use your own AI provider.

**Switch on the extension**
1. Open Settings > Apps > Safari > Extensions > Kaivo and turn it on. Allow it on all websites.
2. In Safari, open any article, tap the page menu in the address bar and choose Kaivo.
3. The tab "Page" summarizes the open page. What you save appears in the app's Library.

**AI summaries for the review**
Summaries come from a provider the user chooses: byPhil Cloud (our hosted option), the user's own API key, or a model
server in the user's own network. For the review you can use:
[TEST ACCOUNT: e-mail address and how the one-time code reaches the reviewer, OR a test API key and its provider]

Before the first request to a server on the internet, the extension and the app name the recipient and ask for
permission. The permission can be withdrawn under Models & API (extension) and Model (app).

**Support Pass (in-app subscription)**
Settings (gear) > Account and Support Pass > sign in with the test account above > Support Pass. Two auto-renewable
subscriptions, monthly and yearly; "Restore purchases" is on the same screen, with the terms of use and the privacy
policy. The pass unlocks (a) AI summaries from byPhil Cloud and (b) Kaivo Cloud, encrypted storage that keeps the
library on all devices: Settings > Sync > Kaivo Cloud. The account is needed because the pass and the stored library
belong to it and work on the user's other devices; everything else works without an account. A pass bought on the web
for the same account is honoured.

**Account deletion**
Settings > Account and Support Pass > Delete account. A subscription bought with Apple is cancelled by the user; the app
says so and opens the subscription settings.

**Website access**
The extension asks for all websites because the reader may summarize, save or highlight any page, and may keep the
library on a server of their own at any address. Page content is read only when the reader asks for it.

**Background modes**
Audio: reading articles aloud and playing podcast episodes. Fetch: refreshing the reader's feeds and library.
**Local network:** only for a model server the reader enters. **Alarms:** only the wake alarm the reader switches on.

---

Before sending:
* This repository is public: type the test account into App Store Connect only, never into this file.
* The test account must work without a code that only we receive (open: a fixed code for one review address, set on the
  server only).
* That account must stand in `BILLING_TESTERS` on the server, or the reviewer's sandbox purchase unlocks nothing.
* The Paid Apps agreement must be active, the server deployed with `APPLE_APP_ID` and the `CLOUD_S3_*` values, and the
  notification address entered, before the app is submitted.
* Check the menu names above on the build that is submitted.
