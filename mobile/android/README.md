# AISH Companion (Android)

A companion for the Kaivou browser extension. Everything goes through the **library** you join (Settings → Library sync: Kaivou Cloud, a Nextcloud/WebDAV
folder or an S3 bucket), end-to-end encrypted:

* **Browser → phone:** what you save in the browser (articles with their summaries and highlights, notes, tags, the feed list) arrives with the library
  sync and is turned into the **Reading list** and **Notes**, to read offline. Pull down in the Reading list to sync now.
* **Phone → browser:** pages summarized on the phone, your highlights and notes go up with the same sync. A link shared from any app → **Kaivou** (or **Send to the
  browser** on a feed item) is queued and becomes an article saved without AI in the library; the browser opens it and you tap **Summarize** there.

* **Feeds:** a basic RSS reader (RSS, Atom, JSON Feed; own parser, no external entities). The feed *list* (URL, name, tags; the
  first tag is the folder) syncs with the extension through the joined **library** (`feeds.bin` beside its records): feeds added, removed or sorted on the phone reach
  the browser, and the other way round. Items and articles never sync as such, each device fetches its own. In a feed item tap **To browser** to queue the link for the
  library, or **Read page** to open it in the in-app web view.
* **Reading list:** the articles of the library, with topics shown as bubbles and a net (tap one, then the topics that share articles with it), with the AI summary as bullets and your highlights and the AI's ghost highlights
  marked in the text (yellow, blue) and listed below. The articles also show the pictures saved inside their text; nothing is loaded from
  the web.
* **Reading tools:** per article, read aloud (play, pause, speed), speed reading (one word at a time, 150–900 wpm), copy or share as
  Markdown (front matter like the extension), archive (swipe left; an Archive filter keeps them), and search over title, site and text.
  **Settings → Backup & restore** exports preferences to a file (never the library code, licence or account) and imports them on a new phone.
* **Highlights:** press and hold a paragraph in the reader to highlight it (again to remove); they are stored on the phone, shown with the
  highlights from the browser, and included in Markdown copy/share.
* **Reader comfort:** typeface (app font Hanken Grotesk, serif, or Atkinson Hyperlegible "easy read"), text size, line spacing and background
  (auto, paper, white, dark) from the **Aa** chip or Settings → Accessibility. From the reader you can also summarize on the phone and
  set a reminder (in an hour, this evening, tomorrow morning; one notification, one tap opens the article).
* **Today** (the first tab): the briefing, what you were reading, a highlight a day. "Continue reading" counts reading done on this phone.
* **Books:** the EPUBs of the library, taken down on first opening and read with the extension's reader (the Gradle task `bundleReader`
  builds it with `node plugin/scripts/build.js ios --kaivo`, so Node is needed to build the app). Highlights sync back. A file on the
  phone cannot be opened: books arrive through the library.
* **Topics:** as on the iPhone (bubbles by use, drag one onto another for both or either); an article's topics can be edited and sync.
* **Ask:** under an article's summary: what was asked elsewhere, the prepared questions, and your own, answered by the on-device model.
  Questions asked on the phone stay on the phone.
* **Home-screen widgets:** day recap, headlines, continue reading, highlight of the day.
* **Layout:** Material 3, bottom tabs Today · Feeds · Library · Notes, Settings behind the gear on Today. From 600 dp width (a Fold's inner screen, tablets, landscape) the
  tabs become a side rail and lists open next to their article; Notes become a grid. The activity handles size changes itself (`configChanges`), so
  folding or unfolding keeps the open article, scroll position and web page. Not yet: tabletop posture / hinge awareness.

## Build
Open `mobile/android` in Android Studio (Koala or newer), let it sync, run on a device. The Gradle wrapper is pinned to 8.13 (the
range the Android Gradle plugin 8.13 supports; Gradle 9.x needs a newer plugin). Unit tests: `./gradlew test`. They use the shared
vectors in `src/test/resources/` (`feed-sync-vector.json`, `sync-vector.json`, `article-v1-vector.json`), copies of `plugin/tests/fixtures/`: keep them identical (CI compares).

## Library
Settings → **Library sync** joins the library of the browser: scan its QR code (Google's code scanner, no camera permission) or paste the code, then the
passphrase. The old pairing through the byPhil inbox is gone from the app: a phone that was paired keeps the articles it received, and its stored keys are removed.

## Notes
* Articles: stored as JSON v2 (the text, `tags` and highlights `hl` of one article), plain text blocks only (`h1 h2 h3 p li q pre`), at most 4 MB after decompression.
  They are stored in the app's private storage (`files/articles`), not readable by other apps, and removed on uninstall.
  The tests read the `article` part of the shared vector.
* Only http(s) links are queued for the browser; the first one in the shared text. They wait on the phone (offline too) until the next library sync.
* Launcher icons are rendered from `plugin/src/icons/icon.svg` (adaptive icon: gradient background + artwork in the safe zone, legacy PNGs for every density, and `ic_launcher-playstore.png` (512 px) for the Play listing).

## Releases
The release workflow (`.github/workflows/release.yml`) builds the app and attaches it to every GitHub release as
`aish-companion.apk` (a fixed name, so `…/releases/latest/download/aish-companion.apk` always works; the landing page links it).
The version follows the extension (`current_version.json`).

Without secrets the APK is debug-signed: it installs fine, but a later switch to a real key means uninstalling first. To sign
properly, create a keystore once and add four repository secrets:

```
keytool -genkeypair -v -keystore aish-release.jks -alias aish -keyalg RSA -keysize 2048 -validity 10000
base64 -i aish-release.jks | pbcopy          # → ANDROID_KEYSTORE_BASE64
# plus ANDROID_KEYSTORE_PASSWORD, ANDROID_KEY_ALIAS (aish), ANDROID_KEY_PASSWORD
```
Keep the keystore somewhere safe: losing it means users must uninstall to update. Shrinking (R8) is off until a release build has been tested on a device.

## Library sync (in progress)
`app/src/main/java/eu/byphil/aishcompanion/sync/` is the phone side of the extension's encrypted sync (Settings → Sync & backup): the value
hash, the key derivation and file format, and the merge, each proven against `sync-vector.json`, which the extension's own code writes
(`node plugin/tests/gen-sync-vector.mjs`, then copy it here; the extension's test208 and the CI step fail when the two drift apart).
Files written by this code decrypt in the extension and the other way round (checked once by hand with a fixed nonce, see SyncVectorTest).
The stores (WebDAV, S3) and the engine are built and tested; `plugin/tests/xsync.mjs` runs the extension's engine and this one against the same folder, taking turns (needs the Android SDK, not part of the normal suite). Not built yet: turning received articles into reading-list entries, the notes screens, the share target, the settings screen and the background job.
