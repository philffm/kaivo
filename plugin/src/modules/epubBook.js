// modules/epubBook.js — what Kaivou needs to know about an EPUB before it takes it into the library (plugin/formats/book-v1.md):
// title, authors, language, cover, whether it is locked (DRM), and the fingerprint KOReader gives the same file, so highlights
// made on a reader find their book. Reads only the parts it needs from the Blob; nothing is kept and nothing leaves.

export const BOOK_MAX_BYTES = 15 * 1024 * 1024;   // the cloud takes files up to 16 MB, encryption and framing included
const ENTRY_MAX = 10 * 1024 * 1024;               // no entry that is read may unpack to more (zip bombs)

export class EpubError extends Error { constructor(kind, message) { super(message || kind); this.kind = kind; } }   // 'notEpub' | 'locked' | 'tooBig'

// ── MD5 (RFC 1321): only to name a file the way KOReader does; not a security measure ──
const S = [7, 12, 17, 22, 5, 9, 14, 20, 4, 11, 16, 23, 6, 10, 15, 21];
const K = Array.from({ length: 64 }, (_, i) => Math.floor(Math.abs(Math.sin(i + 1)) * 2 ** 32) >>> 0);
export function md5Hex(bytes) {
    const n = bytes.length, total = (((n + 8) >> 6) + 1) << 6;
    const data = new Uint8Array(total); data.set(bytes); data[n] = 0x80;
    const view = new DataView(data.buffer);
    view.setUint32(total - 8, (n * 8) >>> 0, true); view.setUint32(total - 4, Math.floor(n / 2 ** 29), true);
    const h = [0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476];
    for (let at = 0; at < total; at += 64) {
        let [a, b, c, d] = h;
        for (let i = 0; i < 64; i++) {
            const round = i >> 4;
            const f = round === 0 ? (b & c) | (~b & d) : round === 1 ? (d & b) | (~d & c) : round === 2 ? b ^ c ^ d : c ^ (b | ~d);
            const g = round === 0 ? i : round === 1 ? (5 * i + 1) % 16 : round === 2 ? (3 * i + 5) % 16 : (7 * i) % 16;
            const x = (a + f + K[i] + view.getUint32(at + g * 4, true)) >>> 0, s = S[round * 4 + (i % 4)];
            a = d; d = c; c = b; b = (b + ((x << s) | (x >>> (32 - s)))) >>> 0;
        }
        [a, b, c, d].forEach((v, i) => { h[i] = (h[i] + v) >>> 0; });
    }
    return h.map((v) => [0, 8, 16, 24].map((s) => ((v >>> s) & 255).toString(16).padStart(2, '0')).join('')).join('');
}

/** KOReader's util.partialMD5: 1 KB at 0, 1 KB, 4 KB, 16 KB … 1 GB (its lshift(1024, -2) is 0), as far as the file goes. */
export async function bookFingerprint(blob) {
    const parts = [];
    for (let i = -1; i <= 10; i++) {
        const at = i < 0 ? 0 : 1024 * 4 ** i;
        if (at >= blob.size) break;
        parts.push(new Uint8Array(await blob.slice(at, at + 1024).arrayBuffer()));
    }
    const all = new Uint8Array(parts.reduce((s, p) => s + p.length, 0));
    parts.reduce((o, p) => { all.set(p, o); return o + p.length; }, 0);
    return md5Hex(all);
}

// ── the zip around the book ──
const bytesOf = async (blob, from, to) => new Uint8Array(await blob.slice(from, to).arrayBuffer());
async function zipEntries(blob) {
    const tail = await bytesOf(blob, Math.max(0, blob.size - 65557), blob.size);
    let end = -1;
    for (let i = tail.length - 22; i >= 0; i--) if (tail[i] === 0x50 && tail[i + 1] === 0x4b && tail[i + 2] === 5 && tail[i + 3] === 6) { end = i; break; }
    if (end < 0) throw new EpubError('notEpub');
    const e = new DataView(tail.buffer, tail.byteOffset + end);
    const count = e.getUint16(10, true), size = e.getUint32(12, true), offset = e.getUint32(16, true);
    if (offset + size > blob.size) throw new EpubError('notEpub');
    const dir = await bytesOf(blob, offset, offset + size), v = new DataView(dir.buffer);
    const out = new Map();
    for (let at = 0, n = 0; n < count && at + 46 <= dir.length; n++) {
        if (v.getUint32(at, true) !== 0x02014b50) throw new EpubError('notEpub');
        const name = v.getUint16(at + 28, true), extra = v.getUint16(at + 30, true), note = v.getUint16(at + 32, true);
        out.set(new TextDecoder().decode(dir.subarray(at + 46, at + 46 + name)), { method: v.getUint16(at + 10, true), packed: v.getUint32(at + 20, true), size: v.getUint32(at + 24, true), local: v.getUint32(at + 42, true) });
        at += 46 + name + extra + note;
    }
    return out;
}
async function zipRead(blob, entry) {
    if (entry.size > ENTRY_MAX) throw new EpubError('tooBig');
    const head = new DataView((await bytesOf(blob, entry.local, entry.local + 30)).buffer);
    const from = entry.local + 30 + head.getUint16(26, true) + head.getUint16(28, true);
    const packed = blob.slice(from, from + entry.packed);
    if (entry.method === 0) return new Uint8Array(await packed.arrayBuffer());
    if (entry.method !== 8) throw new EpubError('notEpub');
    const reader = new Response(await packed.arrayBuffer()).body.pipeThrough(new DecompressionStream('deflate-raw')).getReader();
    const chunks = []; let n = 0;
    for (;;) {
        const { done, value } = await reader.read();
        if (done) break;
        n += value.length;
        if (n > ENTRY_MAX) { reader.cancel(); throw new EpubError('tooBig'); }   // the listed size is only a claim
        chunks.push(value);
    }
    const out = new Uint8Array(n); chunks.reduce((o, c) => { out.set(c, o); return o + c.length; }, 0);
    return out;
}

// ── the book inside ──
const FONT_ONLY = /^http:\/\/(www\.idpf\.org\/2008\/embedding|ns\.adobe\.com\/pdf\/enc#RC)/;   // obfuscated fonts are no lock
const all = (doc, name) => [...doc.getElementsByTagName('*')].filter((el) => el.localName === name);
function joinPath(base, href) {
    const out = base.split('/').slice(0, -1);
    for (const part of decodeURIComponent(href.split('#')[0]).split('/')) { if (part === '..') out.pop(); else if (part && part !== '.') out.push(part); }
    return out.join('/');
}

async function openEpub(blob, parser) {
    const zip = await zipEntries(blob);
    const xml = async (path) => { const e = zip.get(path); if (!e) return null; return parser.parseFromString(new TextDecoder().decode(await zipRead(blob, e)), 'application/xml'); };
    const container = await xml('META-INF/container.xml');
    const root = container && all(container, 'rootfile')[0];
    const opfPath = root && root.getAttribute('full-path');
    const opf = opfPath && await xml(opfPath);
    if (!opf) throw new EpubError('notEpub');
    return { zip, xml, opf, opfPath };
}

const TEXT_MAX = 40 * 1024 * 1024;   // unpacked chapters read at most
const PICTURE = { jpg: 'image/jpeg', jpeg: 'image/jpeg', png: 'image/png', gif: 'image/gif', webp: 'image/webp', svg: 'image/svg+xml' };
const base64 = (bytes) => { let s = ''; for (let i = 0; i < bytes.length; i += 32768) s += String.fromCharCode(...bytes.subarray(i, i + 32768)); return btoa(s); };

/** The chapters in reading order → [{ title, body, picture }]; `body` is an element, so passages can be found in it;
 * picture(href as written in that chapter) → its data address, null when the book does not hold it. */
export async function readChapters(blob, { parser = new DOMParser() } = {}) {
    const { zip, opf, opfPath } = await openEpub(blob, parser);
    const items = new Map(all(opf, 'item').map((i) => [i.getAttribute('id'), i]));
    const out = []; let read = 0;
    // what the book itself says a file is; the ending only where it says nothing (some pictures carry none)
    const declared = new Map(all(opf, 'item').map((i) => [joinPath(opfPath, i.getAttribute('href') || ''), i.getAttribute('media-type') || '']));
    const typeOf = (path) => (Object.values(PICTURE).includes(declared.get(path)) ? declared.get(path) : PICTURE[path.split('.').pop().toLowerCase()]);
    for (const ref of all(opf, 'itemref')) {
        const item = items.get(ref.getAttribute('idref'));
        if (!item || !/html/.test(item.getAttribute('media-type') || '') || /(^|\s)nav(\s|$)/.test(item.getAttribute('properties') || '')) continue;
        const path = joinPath(opfPath, item.getAttribute('href') || '');
        const entry = zip.get(path);
        if (!entry || read + entry.size > TEXT_MAX) continue;
        read += entry.size;
        const source = new TextDecoder().decode(await zipRead(blob, entry));
        let doc = parser.parseFromString(source, 'application/xhtml+xml');
        if (doc.getElementsByTagName('parsererror').length || !all(doc, 'body').length) doc = parser.parseFromString(source, 'text/html');   // many books are not well-formed
        const body = all(doc, 'body')[0];
        if (!body) continue;
        const head = [...body.getElementsByTagName('*')].find((el) => /^h[1-3]$/.test(el.localName) && el.textContent.trim()) || all(doc, 'title')[0];
        const picture = async (href) => {
            if (!href || /^[a-z][a-z0-9+.-]*:/i.test(href)) return null;   // nothing from outside the book
            const found = joinPath(path, href), type = typeOf(found), file = type && zip.get(found);
            return file ? `data:${type};base64,${base64(await zipRead(blob, file))}` : null;
        };
        out.push({ title: head ? head.textContent.replace(/\s+/g, ' ').trim().slice(0, 120) : '', body, picture });
    }
    return out;
}

/**
 * → { id, size, title, authors: [], language, cover: { bytes, type } | null }
 * Throws EpubError: 'notEpub', 'locked' (DRM), 'tooBig'.
 */
export async function readEpub(blob, { name = '', parser = new DOMParser() } = {}) {
    if (blob.size > BOOK_MAX_BYTES) throw new EpubError('tooBig');
    const { zip, xml, opf, opfPath } = await openEpub(blob, parser);
    if (zip.has('META-INF/rights.xml')) throw new EpubError('locked');
    const enc = await xml('META-INF/encryption.xml');
    if (enc && all(enc, 'EncryptionMethod').some((m) => !FONT_ONLY.test(m.getAttribute('Algorithm') || ''))) throw new EpubError('locked');
    const words = (tag) => all(opf, tag).map((el) => el.textContent.replace(/\s+/g, ' ').trim()).filter(Boolean);
    const items = all(opf, 'item');
    const named = (all(opf, 'meta').find((m) => m.getAttribute('name') === 'cover') || { getAttribute: () => null }).getAttribute('content');
    const image = (i) => /^image\/(jpeg|png|gif|webp)$/.test(i.getAttribute('media-type') || '');
    const item = items.find((i) => (i.getAttribute('properties') || '').split(/\s+/).includes('cover-image') && image(i))
        || items.find((i) => named && i.getAttribute('id') === named && image(i))
        || items.find((i) => image(i) && /cover/i.test(i.getAttribute('id') + ' ' + i.getAttribute('href')));
    let cover = null;
    if (item) {
        const entry = zip.get(joinPath(opfPath, item.getAttribute('href') || ''));
        if (entry) { try { cover = { bytes: await zipRead(blob, entry), type: item.getAttribute('media-type') }; } catch (_) { /* a book without its picture is still a book */ } }
    }
    return {
        id: await bookFingerprint(blob), size: blob.size,
        title: (words('title')[0] || name.replace(/\.epub$/i, '') || 'Book').slice(0, 300),
        authors: words('creator').slice(0, 8).map((a) => a.slice(0, 200)),
        language: (words('language')[0] || '').slice(0, 20),
        cover,
    };
}
