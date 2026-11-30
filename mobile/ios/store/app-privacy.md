# App privacy answers (draft, 2026-11-30)

For App Store Connect, "App Privacy". Derived from `plugin/src/privacy.md` and a look at the code (no analytics, crash
reporting or advertising code found in the extension or the app). **Not entered, not legal advice: Phil confirms each line.**

Tracking: **No.**

| Data type (Apple's wording) | When | Linked to the user | Purpose |
| --- | --- | --- | --- |
| Contact Info: Email Address | only with a byPhil account | yes | App Functionality |
| Identifiers: User ID | only with a byPhil account | yes | App Functionality |
| Usage Data: Other Usage Data (request and token counts, last model) | byPhil Cloud, Send to Kindle | yes | App Functionality |
| Purchases: Purchase History (plan and license status; the signed App Store transaction) | account with a pass | yes | App Functionality |
| User Content: Other User Content (the library in Kaivo Cloud: encrypted on the device, we hold no key) | Kaivo Cloud | decide, see below | App Functionality |
| User Content: Other User Content (text sent for a summary) | byPhil Cloud relays it | decide, see below | App Functionality |

Open decisions
1. **Page text.** byPhil only relays it and stores nothing. It passes through OpenRouter to a model provider, which may
   keep it under its own terms; Apple counts that as collection by a third-party partner. The careful answer is to declare
   it, "linked: yes" if the request carries the account (it does, to apply the plan's limits).
2. **Own API key or own model server:** the text goes straight to the provider the reader chose; we receive nothing.
3. **Send to Kindle** (extension): article and Kindle address pass through our server to send one e-mail.
4. **Kaivo Cloud:** files are encrypted on the device and cannot be read by us; we see the account, file counts, sizes,
   times and IP addresses. Whether Apple's "collect" covers data we cannot read is not settled here: the careful answer
   is to declare it, linked.

Once confirmed, the same types go into `App/PrivacyInfo.xcprivacy` (`NSPrivacyCollectedDataTypes`, still empty).

## The privacy policy before submission
`plugin/src/privacy.md` (generated from `site-src/pages/privacy.html`) is written for the browser extension: it says
"AI Summary Helper" and "your browser", and does not mention the iPhone app. Add: the app and its widgets keep the
library on the device; the share extension; sync from the reader's own server or a folder in Files / iCloud Drive; the
wake alarm; read aloud and downloaded episodes stay on the device; the feedback form opens at formbricks.com; a model on
the device, if offered. Also: signing in with an e-mail code, the subscription bought through Apple, Kaivo Cloud (where
it is stored, with whom, for how long after a pass ends, deletion with the account), the six words in the iCloud
Keychain if the reader chooses. Name the app Kaivo.
