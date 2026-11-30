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

**Purchases**
The iOS app sells nothing and links to no purchase. A pass bought outside the App Store keeps working when the user
signs in. [DECIDE: keep this sentence, or sell the pass as an in-app subscription first. See ../APPSTORE.md, Money.]

**Account deletion**
Safari > Kaivo extension > More > Settings > Account > Delete account.

**Website access**
The extension asks for all websites because the reader may summarize, save or highlight any page, and may keep the
library on a server of their own at any address. Page content is read only when the reader asks for it.

**Background modes**
Audio: reading articles aloud and playing podcast episodes. Fetch: refreshing the reader's feeds and library.
**Local network:** only for a model server the reader enters. **Alarms:** only the wake alarm the reader switches on.

---

Before sending:
* This repository is public: type the test account into App Store Connect only, never into this file.
* The test account must work without a code that only we receive. A fixed code for one review address, or an API key with
  a small spending limit, avoids a rejection under 2.1.
* Check the menu names above on the build that is submitted.
