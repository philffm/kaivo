# Kaivou library for KOReader

> **Renamed:** this plugin was called "AISH library". Its id stays `aish.koplugin` (so your settings, login and library carry over). An existing `AISH` folder in KOReader's home folder stays in use (new installs use `Kaivo`); the old collection names (`AISH · Inbox`, `AISH: <name>`, `AISH #<tag>`) are replaced by the new ones at the next sync.

`aish.koplugin` keeps your **encrypted Kaivou library** on an e-reader running [KOReader](https://koreader.rocks):
the AI summaries, the full articles, your highlights and notes. It reads the same encrypted sync place the Kaivou browser
extension writes to your own Nextcloud/WebDAV folder or to Kaivou Cloud, and decrypts it on the reader. Nothing goes
anywhere else.

Highlights and notes go **both ways**: what you mark on the reader appears in the extension, and the other way round.

## What you get

- a folder `Kaivo` in KOReader's home folder, **one EPUB per article** with real **book information**: the source as
  author and publisher, the date saved, the language, the **Kaivou tags as keywords**, the **AI summary as description**,
  the first **Kaivou collection as series** (numbered by date), a **cover made for each article** (always the title, with
  the site and date, and the article's best picture when it has one: icons, logos, avatars and tiny images are never
  used; otherwise the start of the summary), and a
  **table of contents**: **Summary** · the article's own headings · **Key points** (the AI highlights) · **Notes** (your
  notes on the article). Images the extension saved with the article are inside the file (at most 3 MB each, 12 MB per
  article). EPUB is compressed: a text-only article takes a fraction of the HTML's size. Plain HTML files instead:
  *Articles as EPUB* off;
- **newest first**: each file carries the date it was saved in Kaivou, so with *Settings → File browser → Sort by: date
  modified* the Kaivou folder lists your latest saves on top;
- **the Kaivou tabs as collections**, newest first: `Kaivou · Inbox` (not read yet), `Kaivou · Read`, `Kaivou · Archive`;
  your Kaivou collections as `Kaivou: <name>`, and the **10 most used tags** as `Kaivou #<tag>`;
- **highlights as KOReader highlights**: when you open an article, your Kaivou highlights appear as KOReader highlights
  (AI highlights underlined) with their comment as the note;
- **back to Kaivou**: a highlight you make on the reader becomes a Kaivou highlight (with the words around it, as the
  extension saves them); its note becomes the comment. Editing a note edits the comment, removing a highlight deletes it
  (an AI highlight is dismissed). Opening an article marks it read; marking it **finished** in KOReader archives it in
  Kaivou. These go out when you close the article (when Wi-Fi is on) or at the next sync;
- **highlights from your other books** (off until you turn on *Highlights from other books*; it first says how many there
  are): the highlights and notes of the books in KOReader's history go to Kaivou at each sync, under the book's title.
  Comments come back: one written or changed (or removed) in Kaivou becomes the note of that highlight on the reader, at
  the next sync with the book closed; changed on both sides, the reader's wins. The book files are never changed.
  Removing a highlight on the reader removes it in Kaivou; deleting it in Kaivou keeps it in the book. At most 500 new ones per sync. Page bookmarks and highlights without text (a picture area
  in a PDF) are left out;
- **which articles are on the reader**: the newest 20, 50, 100 or 250, or all of them, plus all favourites if you like.
  The download itself covers the whole library (encrypted files); writing a large one can take very long;
- **stopping a sync**: tap the progress message. What is already there is kept and the next sync goes on from there. A
  sync in the background downloads for half a minute at most;
- **gestures** (Settings → Taps and gestures): *Kaivou: sync library*, *Kaivou: open newest unread*, *Kaivou: show Inbox*;
- **automatic sync** when Wi-Fi comes on or the reader wakes up, at most every 30 minutes (not while an article is open,
  and not for five minutes after a sync with problems);
- an **error** stays in a window with a Close button until you close it;
- an article deleted in Kaivou is removed from the reader at the next sync (with its KOReader sidecar and images);
  renaming an article keeps its file, so your reading position stays;
- each sync downloads only the files that changed (ETags); a file that cannot be read (or is too large for the reader's memory) is skipped and tried again later, and a sync that loses the connection stops. A sync from the menu sends until it is done or stopped, what the server does not have yet first; in the background it sends for half a minute at most.

*Download everything again* removes the Kaivou articles from the reader and loads the library anew (highlights and notes
made on the reader are sent first and come back; reading positions start over).

Automatic sync, finished → archive, the tag collections and sending on close can be turned off in *Tools → Kaivou library*.

How the two sides agree: every record carries per-field time stamps, and the reader merges exactly like the extension
(newer field wins, a deletion marker beats older edits; same hashes and rules, checked against the extension's test vector).
A file is written only if the server's copy is still the one the reader knows (`If-Match`); if another device wrote it
first, the two are merged and it is sent again. A server copy that cannot be read is never overwritten.
When a note was changed on both sides since the last sync, the reader's wins.

Feed stubs (feed items not summarized yet) are left out.

## Home

**Kaivou library → Kaivou home** (or the gesture *Kaivou: home*; **Kaivou home as launcher** shows it when KOReader starts and after a book is closed; the top edge opens KOReader’s menu) is one
screen with four panes; the head and the tab bar stay, the middle changes:

- **Today**: what you were reading last with its cover, progress and summary, one of your highlights from articles or books
  (tap for its source, or *Write about it*) and the days of this week you read or wrote;
- **Read**: Inbox, favourites and your other books, paged, each with its status;
- **Write**: today's words, the draft to go on with, *New draft*, *All drafts* and the latest drafts;
- **Highlights**: all your highlights from articles and books, paged; *Open source* or *Write about it* on each.
- The lists in **Read** and **Highlights** turn their page with the buttons at the bottom or with a swipe: left for the next page, right for the one before.

Back goes to Today, then out. The writing desk is still in the menu and as a gesture.

## Drafts

Kaivou notes tagged `#draft` are also Markdown files in `Kaivo/Write/`. **Kaivou library → Drafts** lists them and opens
one in a full-screen editor (hold an entry to delete it here and in Kaivou). New `.md` files put into the folder become
drafts too. A draft changed on the reader and elsewhere is kept twice; earlier texts of a file are in `Write/.history`.
Disconnecting leaves the folder, "Wipe device" removes it. In the extension the drafts are under Notes.

## Install

1. Copy the folder `aish.koplugin` into KOReader's `plugins` folder
   (Kobo: `.adds/koreader/plugins/`, Kindle: `koreader/plugins/`, Android: `koreader/plugins/` on the storage).
2. Restart KOReader. The menu is **Tools (🛠) → Kaivou library**.

## Connect

**With Kaivou Cloud** (accounts with the Support Pass, no server of your own): switch it on in the extension first
(**Settings → Sync & backup → Add a place → Kaivou Cloud**) and keep the six words. On the reader: **Tools → Kaivou
library → Connect with Kaivou Cloud**, enter your e-mail address, then the code from the mail, then the six words. An
e-reader has no camera, so nothing is scanned: to save typing the words, use **Save code as file (KOReader)** in the
extension and copy `kaivo-library.txt` to the reader's home folder (the file holds your words, not your sign-in).
The sign-in renews itself when the reader syncs; after a long time without a sync it ends, and you sign in again (the
library and its key stay). The reader's sign-in is a login to your account: turn on the PIN protection for a reader
that leaves the house. *Disconnect* forgets it.

**With your own server:**

The folder of a library is `kaivo-sync`; one made before the rename lies in `aish-sync`, which the reader finds by
itself when nothing is in `kaivo-sync`.

**With Nextcloud (recommended): Tools → Kaivou library → Connect with Nextcloud (QR code).** Enter the address of your
Nextcloud and the folder of the Kaivou place. The reader shows a QR code: scan it with your phone, log in there and allow
access. The reader gets **its own login** ("Kaivou KOReader" in Nextcloud → Settings → Security → Devices & sessions);
nothing is typed on the reader. Then it asks once for the passphrase of the library.

Other ways:

- **Connect with a code**: in the extension, **Settings → Sync & backup →** your *encrypted* place **→ Show code for the
  phone → Save code as file (KOReader)**. Copy `kaivo-library.txt` (`aish-library.txt` from an older extension works too) into KOReader's home folder (over USB) and choose
  *Connect with a code*; the file is deleted after reading (it holds your login), delete it from the computer too.
  On KOReader for Android the code can also be pasted.
- **Connect manually**: WebDAV address (Nextcloud: `https://host/remote.php/dav/files/<user>/`), user, app password, folder.

**Sync now** in the menu, or put **Kaivou: sync library** on a gesture (Settings → Taps and gestures).

## If the reader is lost

1. In Nextcloud: **Settings → Security → Devices & sessions → Kaivou KOReader → Wipe device**. The reader's login stops
   working at once. The next time the reader is online, the plugin asks Nextcloud, deletes the Kaivou articles, the
   library data, the login and the key, and tells Nextcloud it is done
   ([Nextcloud remote wipe](https://docs.nextcloud.com/server/stable/developer_manual/client_apis/RemoteWipe/index.html)).
   This needs the login made with *Connect with Nextcloud*; a login from a code or typed by hand can only be revoked.
2. If you also distrust the library key that was on the reader: set the encrypted place up again in the extension
   (new key) and connect your devices again.

**Give the reader as little as possible:** a Nextcloud login reaches the whole account (files, calendar, contacts).
Make a Nextcloud user just for the reader (e.g. `phil-reader`), share only the Kaivou folder with it (with edit rights),
and log the reader in as that user. A lost reader then exposes only that folder, and its content is encrypted.

**PIN (optional): Protect login and key with a PIN.** The login and the library key are sealed with a PIN of at least 6
digits (PBKDF2-SHA256, 600,000 rounds → AES-256-GCM); KOReader asks for it once after each start, when the library is
synced. It keeps the settings of a lost reader from giving away your login. Honestly: someone with the copied files and
enough computing power can still try every 6-digit PIN, and the articles already on the reader stay readable (KOReader
opens them as plain files, and e-readers do not encrypt their storage).

## Security

- Decryption happens on the reader with KOReader's own libcrypto (LibreSSL) and zlib, the same scheme as the extension:
  PBKDF2-SHA256 (600,000 rounds) → HKDF → AES-256-GCM. The passphrase is not saved; the key derived from it is
  (in KOReader's settings, sealed when the PIN is on), so later syncs do not repeat the key derivation.
  **Disconnect** forgets login and key, and gives a Nextcloud login made by QR code back to Nextcloud.
- The articles on the reader are plain HTML files, as with any other book on the device.
- Each record is checked: a file whose name does not match the record inside (copied or swapped on the server) is refused.
- The reader writes only what you changed on it (highlights, comments, read marks); it never deletes files on the server.
- S3 places and readable (unencrypted) places are not supported yet.

## Development

```
luajit koreader/tests/run.lua          # the Lua modules: crypto, hashes and merges against plugin/tests/fixtures/sync-vector.json,
                                       # EPUB/ZIP writing,
                                       # highlight reconciling, conditional writes and the 412 merge, rendering
bash koreader/tests/interop.sh         # the extension's own sync engine and the plugin, both ways, over wsgidav with a login
```
Needs `luajit`, `lua-socket`, `node` and `pip install wsgidav cheroot`. CI runs both (job `koreader`).

Layout: `main.lua` (KOReader menu, dialogs, collections) · `aishlib/crypto.lua` · `aishlib/webdav.lua` ·
`aishlib/library.lua` (pull, push, files) · `aishlib/stamps.lua` (hashes, merge) · `aishlib/annots.lua` (KOReader
highlights ↔ Kaivou) · `aishlib/render.lua` · `aishlib/marks.lua` · `aishlib/code.lua` · `aishlib/json.lua`.

## Not yet

S3 places, images the extension did not save (remote ones), reading progress (KOReader's percentage has no place in
Kaivou yet).
