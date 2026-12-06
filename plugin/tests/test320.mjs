// A record of a type this version does not know (another device's reading log, a newer version) is left alone: no error, not
// fetched again until it changes, and never changed or removed here.
import assert from 'assert';
import path from 'path'; import { pathToFileURL } from 'url';
import { createFakeDav } from './fakeDav.mjs';
const imp = (m) => import(pathToFileURL(path.resolve(process.env.AISH_SRC, m)).href);
const { SK, articleRecKey, syncLedgerKey } = await imp('modules/storageKeys.js');
const { createStampStore } = await imp('modules/syncStampStore.js');
const { createDataAdapter } = await imp('modules/syncDataAdapter.js');
const { syncEncryptedPlace, loadOrCreateMeta } = await imp('modules/syncEngine.js');
const { createMeta, nameOf, encryptJson } = await imp('modules/syncCrypto.js');
const { createWebdavStore } = await imp('modules/syncWebdav.js');

const dav = createFakeDav();
const cfg = { url: 'https://cloud.test/dav/', root: 'sync', username: 'phil', password: 'secret' };
const mkStore = () => createWebdavStore(cfg, { fetchFn: dav.fetchFn });
await mkStore().ping();
let clock = 1_000_000;
const data = new Map(), pending = [];
const area = {
  get(keys) { let out = {}; if (typeof keys === 'string') { if (data.has(keys)) out[keys] = data.get(keys); } else if (Array.isArray(keys)) keys.forEach((k) => { if (data.has(k)) out[k] = data.get(k); }); else for (const [k, d] of Object.entries(keys)) out[k] = data.has(k) ? data.get(k) : d; return Promise.resolve(JSON.parse(JSON.stringify(out))); },
  set(obj) { const ch = {}; for (const [k, v] of Object.entries(obj)) { ch[k] = { oldValue: data.get(k), newValue: JSON.parse(JSON.stringify(v)) }; data.set(k, ch[k].newValue); } pending.push(new Promise((r) => setTimeout(async () => { await st.onChanged(ch); r(); }, 0))); return Promise.resolve(); },
  remove(keys) { const ch = {}; for (const k of [].concat(keys)) { ch[k] = { oldValue: data.get(k) }; data.delete(k); } pending.push(new Promise((r) => setTimeout(async () => { await st.onChanged(ch); r(); }, 0))); return Promise.resolve(); },
};
const st = createStampStore({ storage: area, now: () => (clock += 10) });
area.set({ [SK.syncPlaces]: [{ id: 'p1', enabled: true }] });
const adapter = createDataAdapter({ storage: area, hooks: { compose: (b) => b, count: (h) => String(h).split(/\s+/).length } });
const idle = async () => { await new Promise((r) => setTimeout(r, 5)); while (pending.length) await pending.shift(); await new Promise((r) => setTimeout(r, 5)); };
const created = await loadOrCreateMeta(mkStore(), { createMeta, passphrase: 'pw', iterations: 1000 });
const K = { meta: created.meta, keys: created.keys };
const sync = async () => { await idle(); const r = await syncEncryptedPlace({ place: { id: 'p1' }, storage: area, store: mkStore(), keys: K.keys, meta: K.meta, stampStore: st, adapter, now: () => Date.now() }); await idle(); return r; };

await area.set({ [articleRecKey('a1')]: { content: '<p>x</p>', summary: 'S' }, [SK.articlesIndex]: [{ id: 'a1', url: 'https://x.test/a1', title: 'T', timestamp: '2026-01-01T00:00:00Z', tags: [], summary: 'S', archived: false }] });
await idle(); await sync();

// another device's reading log appears on the server
const key = 'activity:dev1_202612';
const name = await nameOf(K.keys, 'activity', 'dev1_202612');
const put = async (n) => dav.files.set('sync/r/' + name, { body: await encryptJson(K.keys, { aish: 'rec/1', key, rev: { t: 1_000_000_000_000 + n, h: 'x' }, f: { 'd:2026-12-06': { t: 1, h: 'y' } }, values: { 'd:2026-12-06': { s: 600 } } }), etag: 'e' + n });
await put(1);
const before = dav.files.get('sync/r/' + name).body;
let r = await sync();
assert.deepEqual(r.errors, [], 'a record of an unknown type is no error');
assert.equal(data.get(syncLedgerKey('p1')).foreign[name], 'e1', 'it is remembered by its etag');
assert.equal(dav.files.get('sync/r/' + name).body, before, 'left alone on the server');
r = await sync();
assert.deepEqual(r.errors, []); assert.equal(r.pulled, 0, 'not fetched again while it is unchanged');
await put(2);
r = await sync(); assert.deepEqual(r.errors, []);
assert.equal(data.get(syncLedgerKey('p1')).foreign[name], 'e2', 'looked at again when it changed');
dav.files.delete('sync/r/' + name);
await sync(); assert.equal((data.get(syncLedgerKey('p1')).foreign || {})[name], undefined, 'forgotten once it is gone');
// a file that is not a record at all is still reported
dav.files.set('sync/r/' + 'f'.repeat(64), { body: new TextEncoder().encode('junk'), etag: 'j' });
r = await sync(); assert.equal(r.errors.length, 1, 'junk is still reported');
console.log('ok');
