// modules/bookStore.js — the EPUBs kept in this browser, so books open without the network. In IndexedDB (files, not
// settings), shared by every extension page. A book that was offloaded stays marked, so it is not brought back by itself;
// the library in the cloud keeps it either way.
const DB = 'aish-books', STORE = 'files';

/** Records by book id in IndexedDB: { get, set, delete, all, clear }. */
function database(idb) {
    const open = () => new Promise((res, rej) => { const r = idb.open(DB, 1); r.onupgradeneeded = () => r.result.createObjectStore(STORE, { keyPath: 'id' }); r.onsuccess = () => res(r.result); r.onerror = () => rej(r.error); });
    const run = async (mode, fn) => {
        const db = await open();
        try { return await new Promise((res, rej) => { const tx = db.transaction(STORE, mode), q = fn(tx.objectStore(STORE)); tx.oncomplete = () => res(q.result); tx.onerror = tx.onabort = () => rej(tx.error); }); }
        finally { db.close(); }
    };
    return { get: (id) => run('readonly', (s) => s.get(id)), set: (rec) => run('readwrite', (s) => s.put(rec)), delete: (id) => run('readwrite', (s) => s.delete(id)), all: () => run('readonly', (s) => s.getAll()), clear: () => run('readwrite', (s) => s.clear()) };
}

export function createBookStore(db = database(globalThis.indexedDB)) {
    return {
        /** → the EPUB (Blob), or null when it is not here. */
        async get(id) { const r = await db.get(id); return (r && r.file) || null; },
        put: (id, file) => db.set({ id, file, size: file.size }),
        /** Takes the file out of this browser and remembers that this was wanted. */
        offload: (id) => db.set({ id, off: true, size: 0 }),
        remove: (id) => db.delete(id),
        clear: () => db.clear(),
        /** → { kept: Map id → size, off: Set of ids } */
        async state() {
            const all = (await db.all()) || [];
            return { kept: new Map(all.filter((r) => r.file).map((r) => [r.id, r.size])), off: new Set(all.filter((r) => r.off).map((r) => r.id)) };
        },
    };
}

/** The EPUB of a book: the copy here, else from the library (and then kept). A browser that cannot keep it still gets it. */
export async function bookFile(store, cloud, id) {
    try { const here = await store.get(id); if (here) return here; } catch (e) { console.warn('[Books]', e.message); }
    const file = new Blob([await cloud.fetchFile(id)], { type: 'application/epub+zip' });
    try { await store.put(id, file); } catch (e) { console.warn('[Books] not kept:', e.message); }
    return file;
}

/** Brings the books of the shelf into this browser, one after the other; offloaded ones stay away. Stops at the first failure. */
export async function keepBooks(store, cloud, books, onOne = () => {}) {
    const { kept, off } = await store.state();
    for (const id of kept.keys()) if (!books.some((b) => b.id === id)) await store.remove(id);   // gone from the library
    for (const b of books) {
        if (kept.has(b.id) || off.has(b.id)) continue;
        try { await store.put(b.id, new Blob([await cloud.fetchFile(b.id)], { type: 'application/epub+zip' })); } catch (e) { console.warn('[Books] not kept:', e.message); return; }
        onOne(b.id);
    }
}
