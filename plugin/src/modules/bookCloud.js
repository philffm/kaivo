// modules/bookCloud.js — books in the library's place (plugin/formats/book-v1.md): `b/<name>.epub` and `b/<name>.card`,
// both encrypted. Not sync records: engines list `r/` only. `open()` → { store, keys, place } of the library, or null.
import { encryptJson, decryptJson, encryptBytes, decryptBytes, nameOf } from './syncCrypto.js';
import { readEpub } from './epubBook.js';

export const BOOK_DIR = 'b';
export const CARD_VERSION = 'book/1';

export function createBookCloud({ open, read = readEpub, thumbnail = async () => '', now = () => Date.now() }) {
    const need = async () => { const lib = await open(); if (!lib) throw Object.assign(new Error('no library'), { kind: 'noLibrary' }); return lib; };
    const paths = async (keys, id) => { const n = await nameOf(keys, 'book', id); return { card: `${BOOK_DIR}/${n}.card`, epub: `${BOOK_DIR}/${n}.epub` }; };
    const isCard = (c) => !!c && c.aish === CARD_VERSION && /^[0-9a-f]{32}$/.test(String(c.id)) && typeof c.title === 'string';

    /** → [card], newest first. `known` (path → { etag, card }) is asked first and brought up to date. */
    async function list(known = {}) {
        const { store, keys } = await need();
        const files = (await store.list(BOOK_DIR)).filter((f) => f.path.endsWith('.card'));
        const kept = {};
        for (const f of files) {
            if (f.etag && known[f.path] && known[f.path].etag === f.etag) { kept[f.path] = known[f.path]; continue; }
            try {
                const got = await store.get(f.path);
                const card = got && await decryptJson(keys, got.bytes);
                if (isCard(card)) kept[f.path] = { etag: f.etag, card };
            } catch (_) { /* one unreadable card hides one book, not the shelf */ }
        }
        return { known: kept, books: Object.values(kept).map((k) => k.card).sort((a, b) => b.added - a.added) };
    }

    /** → { card, already }. The EPUB goes up first: a card never stands for a file that is not there. */
    async function add(file) {
        const { store, keys } = await need();
        const book = await read(file, { name: file.name || '' });
        const at = await paths(keys, book.id);
        const there = await store.get(at.card);
        if (there) { try { const card = await decryptJson(keys, there.bytes); if (isCard(card)) return { card, already: true }; } catch (_) { /* written anew */ } }
        let cover = '';
        if (book.cover) { try { cover = await thumbnail(book.cover); } catch (_) { cover = ''; } }
        const card = { aish: CARD_VERSION, id: book.id, title: book.title, authors: book.authors, language: book.language, size: book.size, added: now(), cover };
        await store.put(at.epub, await encryptBytes(keys, new Uint8Array(await file.arrayBuffer())), { contentType: 'application/octet-stream' });
        await store.put(at.card, await encryptJson(keys, card), { contentType: 'application/octet-stream' });
        return { card, already: false };
    }

    /** → the EPUB's bytes. */
    async function fetchFile(id) {
        const { store, keys } = await need();
        const got = await store.get((await paths(keys, id)).epub);
        if (!got) throw Object.assign(new Error('gone'), { kind: 'gone' });
        return decryptBytes(keys, got.bytes);
    }

    /** The briefing is kept on the card: made once, not on every device. → the card as it is now. */
    async function setBriefing(id, briefing) {
        const { store, keys } = await need();
        const at = await paths(keys, id);
        const got = await store.get(at.card);
        if (!got) throw Object.assign(new Error('gone'), { kind: 'gone' });
        const card = await decryptJson(keys, got.bytes);
        if (!isCard(card)) throw Object.assign(new Error('gone'), { kind: 'gone' });
        const next = { ...card, briefing };
        await store.put(at.card, await encryptJson(keys, next), { contentType: 'application/octet-stream' });
        return next;
    }

    /** Card first: a half-done removal leaves no book on a shelf that cannot be opened. */
    async function remove(id) {
        const { store, keys } = await need();
        const at = await paths(keys, id);
        await store.remove(at.card);
        await store.remove(at.epub);
    }

    return { list, add, fetchFile, setBriefing, remove };
}
