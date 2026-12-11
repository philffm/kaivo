# Books in the library (EPUB) — format v1, in progress

Books are not articles: a library record is held on every device, encrypted and synced whole, and the cloud takes files of
up to 16 MB. So a book is two things.

| Part | Where | Size |
| --- | --- | --- |
| Book card: title, authors, language, size, added, cover thumbnail, briefing | cloud `b/<name>.card`, encrypted | about 20–30 KB |
| The EPUB itself | cloud `b/<name>.epub`, encrypted | as it is, up to 15 MB |

**Not a sync record.** Engines that exist today (extension, KOReader, and the apps already shipped) accept only
`article`, `hl`, `coll`, `note` below `r/`; any other type is reported as "not a record" on every sync. Both engines list
only `r/`, so a folder of its own (`b/`) is invisible to them. `<name>` is an HMAC of the fingerprint, as record names are,
so the server learns nothing about which book it is.

- `<fingerprint>` is KOReader's `partialMD5` of the file: highlights a reader sends from "other books" carry the same id.
- A device keeps the cards. The extension also keeps every EPUB in the browser (IndexedDB, `bookStore.js`) so books open
  without the network; each can be offloaded (shelf, or Settings → Storage), and then stays in the cloud only until opened.
- Only with a library sync (byPhil Cloud, WebDAV, S3 or a folder). Locked (DRM) books are refused.
- Deleting a book deletes both files.

## Briefing and quotes without sending the book

A whole book costs far too many tokens. The briefing asks the model for what it already knows, from title, authors and
language only: what the book argues, its main ideas, who it is for, and a few well-known quotes, each from a single place.

- The model may say it does not know the book; then nothing is made up, and the offer is to brief from the table of
  contents and the opening pages instead (small, shown as such, with the size before sending).
- Only when asked for, with a button that names the provider: title and author already tell it what is being read.
- Models misquote. Every quote is searched for in the EPUB on this device (fetched again if needed; matched with
  `content/anchor.js`): found → shown with its chapter and usable as a highlight; not found → shown as "not found in your
  copy" (translated editions will often miss).
- The briefing is stored on the book card: made once, not on every device.
- It carries topics as articles do (`tags`: the category first, then up to four; `tagEn`: tag → English name). Every device
  teaches the English names to its topic lexicon; the Library's topic pick and search narrow the books by them.
- The briefing says that it comes from the model's knowledge, not from reading this copy.
- Nothing of the book's text leaves the device unless one of these fallbacks is chosen.

## State

1. Done: reading an EPUB (`plugin/src/modules/epubBook.js`).
2. Done: cards and EPUBs in `b/` (`bookCloud.js`), tried against a WebDAV test server. Open: confirm on the byPhil Cloud
   server that it accepts that path, and that 15 MB plus encryption stays under its 16 MB limit.
3. Done: shelf above the Library list, "Add book", cover, download, delete, drop anywhere (`bookShelf.js`). Open: show the
   space used and left.
4. Done: briefing from title and authors (`bookBrief.js`, `bookBriefView.js`), chapters in `epubBook.js`, quotes checked (also near matches, marked as such) on
   the device; a found quote can be saved as a highlight of the book (id `bb_…`; it shows in Notes, it is not sent into the
   book on a reader). A model that does not know the book says so. Not built: the fallback from contents and opening pages.
   Reading: `bookReader.js` opens a book chapter by chapter in the extension; highlights are drawn and made there; where it
   was left is kept per device. Later: iOS.
5. Done: KOReader (`aishlib/shelf.lua`): a sync that is asked for puts new books into the folder `Kaivou Books`, beside the
   Kaivou folder, so their highlights count as those of other books. A book comes once; removing it in Kaivou keeps the file.
   Not yet seen on a device. Later iOS.
6. To check with a Kindle mounted: `bookFingerprint` equals `partial_md5_checksum` in a book's `.sdr/metadata.epub.lua`.
