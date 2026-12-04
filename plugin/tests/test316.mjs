// Books stay in this browser and can be offloaded (modules/bookStore.js).
import { setup, imp } from './harness.mjs'; import assert from 'assert';
setup({});
const { createBookStore, bookFile, keepBooks } = await imp('modules/bookStore.js');
const rows = new Map();
const store = createBookStore({ get: async (id) => rows.get(id), set: async (r) => { rows.set(r.id, r); }, delete: async (id) => { rows.delete(id); }, all: async () => [...rows.values()], clear: async () => { rows.clear(); } });
let fetched = [];
const cloud = { fetchFile: async (id) => { fetched.push(id); if (id === 'broken') throw new Error('offline'); return new Uint8Array(id === 'a' ? 3 : 5); } };
assert.equal((await bookFile(store, cloud, 'a')).size, 3); assert.equal((await bookFile(store, cloud, 'a')).size, 3); assert.deepEqual(fetched, ['a'], 'fetched once, then from here');
await store.put('old', new Blob(['x']));
fetched = []; await keepBooks(store, cloud, [{ id: 'a' }, { id: 'b' }]);
assert.deepEqual(fetched, ['b']); assert.deepEqual([...(await store.state()).kept], [['a', 3], ['b', 5]], 'what left the library leaves the browser');
await store.offload('a'); fetched = []; await keepBooks(store, cloud, [{ id: 'a' }, { id: 'b' }]);
assert.deepEqual(fetched, [], 'an offloaded book does not come back by itself'); assert((await store.state()).off.has('a'));
await bookFile(store, cloud, 'a'); assert((await store.state()).kept.has('a'), 'opening it brings it back');
fetched = []; await keepBooks(store, cloud, [{ id: 'broken' }, { id: 'c' }]); assert.deepEqual(fetched, ['broken'], 'without the network it stops at once');
const full = createBookStore({ get: async () => undefined, set: async () => { throw new Error('QuotaExceededError'); }, delete: async () => {}, all: async () => [], clear: async () => {} });
assert.equal((await bookFile(full, cloud, 'a')).size, 3, 'a browser that cannot keep it still gets it');
// deleting the history takes the files along
const { deleteData } = await imp('modules/dataReset.js');
const area = { get: (k, cb) => cb({}), remove: (k, cb) => cb(), clear: (cb) => cb() };
await deleteData(['articles'], { local: area, sync: null, books: store }); assert.equal(rows.size, 0);
