// An EPUB is read for the library (modules/epubBook.js): metadata, cover, locks, and KOReader's fingerprint of the file.
import { setup, imp } from './harness.mjs'; import assert from 'assert';
import zlib from 'node:zlib'; import crypto from 'node:crypto';
const { w } = setup({});
const B = await imp('modules/epubBook.js');
const parser = new w.DOMParser();

for (const n of [0, 1, 55, 56, 63, 64, 65, 1000, 12288]) { const x = crypto.randomBytes(n); assert.equal(B.md5Hex(new Uint8Array(x)), crypto.createHash('md5').update(x).digest('hex'), 'md5 of ' + n); }
// KOReader: 1 KB at 0, 1024, 4096, 16384 … as far as the file goes (offsets confirmed with LuaJIT's bit.lshift)
const big = crypto.randomBytes(70000);
const want = crypto.createHash('md5'); for (const at of [0, 1024, 4096, 16384, 65536]) want.update(big.subarray(at, at + 1024));
assert.equal(await B.bookFingerprint(new Blob([big])), want.digest('hex'));

function zip(files) {
    const local = [], dir = []; let at = 0;
    for (const [name, content, deflate = true] of files) {
        const raw = Buffer.from(content), data = deflate ? zlib.deflateRawSync(raw) : raw, n = Buffer.from(name);
        const h = Buffer.alloc(30); h.writeUInt32LE(0x04034b50, 0); h.writeUInt16LE(deflate ? 8 : 0, 8); h.writeUInt32LE(data.length, 18); h.writeUInt32LE(raw.length, 22); h.writeUInt16LE(n.length, 26);
        const c = Buffer.alloc(46); c.writeUInt32LE(0x02014b50, 0); c.writeUInt16LE(deflate ? 8 : 0, 10); c.writeUInt32LE(data.length, 20); c.writeUInt32LE(raw.length, 24); c.writeUInt16LE(n.length, 28); c.writeUInt32LE(at, 42);
        local.push(h, n, data); dir.push(c, n); at += 30 + n.length + data.length;
    }
    const d = Buffer.concat(dir), e = Buffer.alloc(22); e.writeUInt32LE(0x06054b50, 0); e.writeUInt16LE(files.length, 8); e.writeUInt16LE(files.length, 10); e.writeUInt32LE(d.length, 12); e.writeUInt32LE(at, 16);
    return new Blob([Buffer.concat([...local, d, e])]);
}
const container = '<?xml version="1.0"?><container xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OEBPS/book.opf"/></rootfiles></container>';
const opf = (extra) => `<?xml version="1.0"?><package xmlns="http://www.idpf.org/2007/opf" xmlns:dc="http://purl.org/dc/elements/1.1/"><metadata><dc:title> The  Well </dc:title><dc:creator>A. Writer</dc:creator><dc:creator>B. Editor</dc:creator><dc:language>en</dc:language>${extra}</metadata><manifest><item id="c1" href="img/front%20page.png" media-type="image/png" properties="cover-image"/></manifest></package>`;
const files = [['mimetype', 'application/epub+zip', false], ['META-INF/container.xml', container], ['OEBPS/book.opf', opf('')], ['OEBPS/img/front page.png', '\x89PNG fake']];
const book = await B.readEpub(zip(files), { parser });
assert.equal(book.title, 'The Well'); assert.deepEqual(book.authors, ['A. Writer', 'B. Editor']); assert.equal(book.language, 'en');
assert.equal(book.cover.type, 'image/png'); assert(book.cover.bytes.length > 4); assert.match(book.id, /^[0-9a-f]{32}$/);

const kind = async (blob) => B.readEpub(blob, { parser }).then(() => 'read', (e) => e.kind);
const enc = (alg) => ['META-INF/encryption.xml', `<encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><EncryptedData xmlns="http://www.w3.org/2001/04/xmlenc#"><EncryptionMethod Algorithm="${alg}"/></EncryptedData></encryption>`];
assert.equal(await kind(zip([...files, enc('http://www.w3.org/2001/04/xmlenc#aes128-cbc')])), 'locked');
assert.equal(await kind(zip([...files, enc('http://www.idpf.org/2008/embedding')])), 'read', 'obfuscated fonts are no lock');
assert.equal(await kind(zip([...files, ['META-INF/rights.xml', '<rights/>']])), 'locked');
assert.equal(await kind(new Blob(['not a zip at all'])), 'notEpub');
assert.equal(await kind(zip([['a.txt', 'x']])), 'notEpub');
assert.equal(await kind(new Blob([new Uint8Array(B.BOOK_MAX_BYTES + 1)])), 'tooBig');
assert.equal(await kind(zip([...files.slice(0, 2), ['OEBPS/book.opf', ' '.repeat(11 * 1024 * 1024)]])), 'tooBig', 'a bomb is not unpacked');
console.log('PASS');
