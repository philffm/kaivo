// A book as the extension puts it into a library, for the plugin's test (same keys as plugin/tests/fixtures/sync-vector.json):
//   node koreader/tests/gen-book-vector.mjs   → writes koreader/tests/book-vector.json
import fs from 'fs'; import path from 'path'; import { fileURLToPath } from 'url';
import { openMeta } from '../../plugin/src/modules/syncCrypto.js';
import { createBookCloud } from '../../plugin/src/modules/bookCloud.js';
import { bookFingerprint } from '../../plugin/src/modules/epubBook.js';

const here = path.dirname(fileURLToPath(import.meta.url));
const vec = JSON.parse(fs.readFileSync(path.join(here, '../../plugin/tests/fixtures/sync-vector.json'), 'utf8')).crypto;
const { keys } = await openMeta(vec.meta, { passphrase: vec.passphrase });
const bytes = new Uint8Array(3000).map((_, i) => (i * 31 + (i >> 8)) & 255);   // not a real EPUB: the plugin only carries it
const files = {};
const store = { get: async (p) => (files[p] ? { bytes: files[p] } : false), put: async (p, b) => { files[p] = b; }, list: async () => [], remove: async () => {} };
const blob = new Blob([bytes]);
const id = await bookFingerprint(blob);
const read = async () => ({ id, title: 'Über Brunnen: a "deep" book?', authors: ['Ada Quell'], language: 'de', size: bytes.length, cover: null });
await createBookCloud({ open: async () => ({ store, keys }), read, now: () => 1 }).add({ name: 'wells.epub', arrayBuffer: async () => blob.arrayBuffer() });
const name = Object.keys(files).find((p) => p.endsWith('.card')).slice(2);
const b64 = (b) => Buffer.from(b).toString('base64');
fs.writeFileSync(path.join(here, 'book-vector.json'), JSON.stringify({ id, name, card: b64(files['b/' + name]), epub: b64(files['b/' + name.replace('.card', '.epub')]), plain: b64(bytes) }, null, 1) + '\n');
