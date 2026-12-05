// Books live beside the library's records, encrypted, in b/ (modules/bookCloud.js).
import { setup, imp } from './harness.mjs'; import assert from 'assert';
setup({});
const C = await imp('modules/syncCrypto.js');
const { createBookCloud } = await imp('modules/bookCloud.js');
const keys = await C.subKeys(new Uint8Array(32).fill(7));
const files = new Map(); const log = []; let n = 0;
const store = {
    async list(p) { return [...files].filter(([k]) => k.startsWith(p + '/')).map(([path, f]) => ({ path, etag: f.etag })); },
    async get(p) { return files.has(p) ? files.get(p) : null; },
    async put(p, bytes) { log.push('put ' + p.split('.').pop()); files.set(p, { bytes: new Uint8Array(bytes), etag: 'e' + ++n }); return {}; },
    async remove(p) { log.push('remove ' + p.split('.').pop()); return files.delete(p); },
};
const secret = new TextEncoder().encode('PK the whole text of the book');
const read = async () => ({ id: 'ab'.repeat(16), size: secret.length, title: 'The Well', authors: ['A. Writer'], language: 'en', cover: { bytes: new Uint8Array(1), type: 'image/png' } });
const cloud = createBookCloud({ open: async () => ({ store, keys }), read, thumbnail: async () => 'data:image/jpeg;base64,AA==', now: () => 5 });
const file = new Blob([secret]);
const first = await cloud.add(file);
assert.equal(first.already, false); assert.deepEqual(log, ['put epub', 'put card'], 'the book before its card');
assert([...files.keys()].every((k) => /^b\/[0-9a-f]{64}\.(epub|card)$/.test(k)), 'opaque names, outside r/');
for (const f of files.values()) assert(!Buffer.from(f.bytes).toString('latin1').match(/Well|Writer|whole text/), 'nothing readable on the server');
assert.equal((await cloud.add(file)).already, true); assert.equal(log.length, 2, 'not uploaded twice');
const shelf = await cloud.list();
assert.deepEqual(shelf.books.map((b) => b.title), ['The Well']);
const gets = store.get; store.get = async () => { throw new Error('asked again'); };
assert.equal((await cloud.list(shelf.known)).books.length, 1, 'a known card is not downloaded again');
store.get = gets;
assert.deepEqual(await cloud.fetchFile(first.card.id), secret);
files.set('b/junk.card', { bytes: new Uint8Array(40), etag: 'x' });
assert.equal((await cloud.list()).books.length, 1, 'an unreadable card hides only itself');
log.length = 0; await cloud.remove(first.card.id);
assert.deepEqual(log, ['remove card', 'remove epub']);
await assert.rejects(cloud.fetchFile(first.card.id), (e) => e.kind === 'gone');
await assert.rejects(createBookCloud({ open: async () => null }).add(file), (e) => e.kind === 'noLibrary');
// through the real cloud client against the server's rules: it takes only files that start like encrypted ones
const { createFakeCloud } = await import('./fakeCloud.mjs');
const { createCloudStore } = await imp('modules/syncCloud.js');
const server = createFakeCloud();
const onCloud = createBookCloud({ open: async () => ({ keys, store: createCloudStore({ root: 'kaivo-sync' }, { getToken: async () => 'session', fetchFn: server.fetchFn }) }), read, thumbnail: async () => '' });
const up = await onCloud.add(file);
assert.equal((await onCloud.list()).books.length, 1);
assert.deepEqual(await onCloud.fetchFile(up.card.id), secret);
await onCloud.remove(up.card.id); assert.equal(server.files.size, 0);
const { fileKind, bookMenuItems } = await imp('modules/bookShelf.js');
const done = [], act = (n) => () => done.push(n), acts = { download: act('download'), offload: act('offload'), keep: act('keep'), remove: act('remove') };
for (const here of [true, false]) for (const item of bookMenuItems({ here, ...acts })) item.run();
assert.deepEqual(done, ['download', 'offload', 'remove', 'download', 'keep', 'remove']);
assert.deepEqual(bookMenuItems({ here: true, ...acts }).map((i) => !!i.danger), [false, false, true], 'delete stands last and apart');
assert.deepEqual([{ name: 'a.EPUB' }, { name: 'b.pdf' }, { name: 'c', type: 'application/pdf' }, { name: 'd.txt' }, null].map(fileKind), ['book', 'pdf', 'pdf', '', '']);
console.log('PASS');
