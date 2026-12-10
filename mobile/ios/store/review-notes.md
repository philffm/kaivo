# App Review notes (draft, 2026-12-01)

Paste the English text below into App Store Connect: the version page under "App Review Information", and for external
testing under TestFlight > Test Information > "Beta App Review Information". Leave **"Sign-in required" unticked**: the
app works without an account, and the account features can be reached with Sign in with Apple.

---

Kaivou is a reading app with a Safari web extension.

**No account or sign-in is needed** to save, read, highlight, follow feeds or use your own AI provider.

**Switch on the extension**
1. Open Settings > Apps > Safari > Extensions > Kaivou and turn it on. Allow it on all websites.
2. In Safari, open any article, tap the page menu in the address bar and choose Kaivou.
3. The tab "Page" summarizes the open page. What you save appears in the app's Library.

**AI summaries for the review**
Summaries come from a provider the user chooses: byPhil Cloud (our hosted option, part of the Support Pass), the
user's own API key, or a model server in the user's own network. For the review: sign in with Apple in the app
(Settings > Account and Support Pass) and buy the Support Pass as a sandbox purchase; the app then summarizes through
byPhil Cloud. No test account is needed.

Before the first request to a server on the internet, the extension and the app name the recipient and ask for
permission. The permission can be withdrawn under Models & API (extension) and Settings > Model for summaries (app).

**Support Pass (in-app subscription)**
Settings (gear) > Account and Support Pass > Sign in with Apple > Support Pass. Two auto-renewable
subscriptions, monthly and yearly; "Restore purchases" is on the same screen, with the terms of use and the privacy
policy. The pass unlocks (a) AI summaries from byPhil Cloud and (b) Kaivou Cloud, encrypted storage that keeps the
library on all devices: Settings > Sync > Kaivou Cloud. The account is needed because the pass and the stored library
belong to it and work on the user's other devices; everything else works without an account. A pass bought on the web
for the same account is honoured.

**Account deletion**
Settings > Account and Support Pass > Delete account. A subscription bought with Apple is cancelled by the user; the app
says so and opens the subscription settings.

**Website access**
The extension asks for all websites because the reader may summarize, save or highlight any page, and may keep the
library on a server of their own at any address. Page content is read only when the reader asks for it.

**Camera:** only to scan the code of the reader's own library, shown by Kaivou on their computer (Settings > Sync >
Scan code). No picture is stored or sent.

**Background modes**
Audio: reading articles aloud and playing podcast episodes. Fetch: refreshing the reader's feeds and library.
**Local network:** only for a model server the reader enters. **Alarms:** only the wake alarm the reader switches on.

---

Before sending:
* Sign in with Apple lets the reviewer in with any Apple ID. Before submitting set `APPLE_SANDBOX_OPEN=true` on the
  server, so that the reviewer's sandbox purchase unlocks the pass; set it back to false after the approval.
* The Paid Apps agreement must be active, the server deployed with `APPLE_APP_ID` and the `CLOUD_S3_*` values, and the
  notification address entered, before the app is submitted.
* Check the menu names above on the build that is submitted.

---

## TestFlight, external group (not entered)

**Beta App Description**

Kaivou is a reading app with a Safari extension: save articles, get summaries from the AI you choose, highlight what
matters, follow feeds, and keep your library in step with your computer.

**What to Test**

Switch on the extension (Settings > Apps > Safari > Extensions > Kaivou), save and summarize a few pages, check that each
highlight stays with its own page, and, if you use Kaivou on a computer, connect your library under Settings > Sync.

Before a build goes to external testers: the "Paid Apps" agreement active (else the purchase screen offers nothing), and
`APPLE_SANDBOX_OPEN=true` on the server while Apple reviews. It gives **every** TestFlight tester the pass for free, with
the cloud's costs: keep the group invite-only, and set it back to false afterwards.

