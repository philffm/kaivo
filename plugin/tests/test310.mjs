// byPhil Cloud: the store speaks byPhil's routes, errors read plainly, and only encrypted places with the suggested words go there.
import assert from 'assert';
import path from 'path'; import { pathToFileURL } from 'url';
import { createFakeCloud } from './fakeCloud.mjs';
const imp = (m) => import(pathToFileURL(path.resolve(process.env.AISH_SRC, m)).href);
const { createCloudStore, cloudStatus, CLOUD_CONNECTION } = await imp('modules/syncCloud.js');
const { createSyncService, cleanConnection } = await imp('modules/syncService.js');
const { createMeta } = await imp('modules/syncCrypto.js');
const { suggest } = await imp('modules/syncPassphrase.js');
const { makeStore } = await imp('modules/syncStores.js');
const { SK } = await imp('modules/storageKeys.js');
void createMeta;

const server = createFakeCloud();
const opts = { getToken: async () => 'session', fetchFn: server.fetchFn };
const store = createCloudStore({ root: 'aish-sync' }, opts);
assert.equal(await store.ping(), true);
const rec = new Uint8Array(40); rec[0] = 1;
const a = await store.put('r/one', rec, { ifNoneMatch: '*' });
assert.ok(a.etag && !a.etag.includes('"'));
assert.ok(server.files.has('aish-sync/r/one'), 'under the place’s folder');
assert.deepEqual((await store.list('r')).map((f) => [f.path, f.etag]), [['r/one', a.etag]]);
assert.deepEqual([...(await store.get('r/one')).bytes], [...rec]);
assert.equal(await store.get('r/none'), null);
await assert.rejects(store.put('r/one', rec, { ifNoneMatch: '*' }), (e) => e.status === 412);
await assert.rejects(store.put('index.html', '<p>readable</p>'), (e) => e.status === 415 && e.kind === 'permanent');
assert.equal(await store.remove('r/one'), true);
assert.equal(await store.remove('r/one'), false);

// plain words for what can go wrong
const says = async (over, re, kind) => { const s = createFakeCloud(over); await assert.rejects(createCloudStore({ root: 'x' }, { getToken: async () => 'session', fetchFn: s.fetchFn }).put('r/a', rec), (e) => re.test(e.message) && e.kind === kind); };
await says({ token: 'other' }, /Sign in/, 'auth');
await says({ pass: false }, /Support Pass/, 'permanent');
await says({ quota: 1 }, /storage is full/, 'permanent');
await assert.rejects(createCloudStore({ root: 'x' }, { getToken: async () => '', fetchFn: server.fetchFn }).ping(), /Sign in/);
await assert.rejects(createCloudStore({ root: 'x' }, { ...opts, fetchFn: async () => { throw new TypeError('offline'); } }).ping(), (e) => e.kind === 'retry');
await assert.rejects(createCloudStore({ root: 'x' }, { ...opts, fetchFn: createFakeCloud({ available: false }).fetchFn }).ping(), /not available/);
assert.deepEqual(await cloudStatus({ ...opts, fetchFn: createFakeCloud({ available: false }).fetchFn }), { available: false }, 'a server without the cloud: not offered');

// the store the background builds takes the account's session from storage
globalThis.chrome = { storage: { local: { get: (keys, cb) => cb({ [SK.token]: 'session' }) } } };
assert.equal(await (await makeStore(CLOUD_CONNECTION, { root: 'aish-sync' }, {}, { fetchFn: server.fetchFn })).ping(), true);

// the service: one fixed entry, encrypted places only, the suggested words for a new library
assert.deepEqual(cleanConnection({ service: 'cloud', url: 'https://evil.test', name: 'x' }), CLOUD_CONNECTION);
const data = new Map();
const storage = { async get(k) { const out = {}; if (Array.isArray(k)) for (const x of k) { if (data.has(x)) out[x] = data.get(x); } else for (const [x, d] of Object.entries(k)) out[x] = data.has(x) ? data.get(x) : d; return out; }, async set(o) { for (const [k, v] of Object.entries(o)) data.set(k, v); }, async remove(k) { for (const x of [].concat(k)) data.delete(x); } };
const fresh = createFakeCloud();
const svc = createSyncService({ storage, makeStore: (c, p) => makeStore(c, p, {}, { fetchFn: fresh.fetchFn }), stampStore: null });
const add = (place) => svc.add({ connection: { service: 'cloud' }, place: { name: 'byPhil Cloud', root: 'aish-sync', mode: 'encrypted', direction: 'twoway', ...place }, secret: {} });
await assert.rejects(add({ mode: 'readable', direction: 'publish', scope: 'all' }), /encrypted places only/);
await assert.rejects(add({ passphrase: 'my own long passphrase 42' }), /six words/);
assert.equal(fresh.files.size, 0, 'nothing written by a refused place');
const words = suggest();
const made = await add({ passphrase: words });
assert.ok(made.newLibrary && fresh.files.has('aish-sync/meta.json'));
await svc.add({ connectionId: CLOUD_CONNECTION.id, place: { name: 'Backup', root: 'backup', mode: 'encrypted', direction: 'push', passphrase: suggest() }, secret: {} });
await add({ passphrase: words, ackBackup: true, root: 'aish-sync' });   // chosen again: joins, and there is still one entry
assert.equal(data.get(SK.syncConnections).filter((c) => c.service === 'cloud').length, 1);
// the code for a phone or an e-reader: the words and the folder, never the session
{
  const { parsePhoneCode } = await imp('modules/syncPhoneCode.js');
  const code = await svc.phoneCode(made.id);
  assert.ok(code.startsWith('aish-library://v1?k=cloud&r=aish-sync&w=') && !code.includes('session') && !/[?&][unp]=/.test(code), code);
  assert.deepEqual(parsePhoneCode(code), { kind: 'cloud', url: '', username: '', password: '', root: 'aish-sync', words });
}
// the folder: a new library in kaivo-sync, one from before the rename is joined where it lies
{
  const device = (server) => { const held = new Map(); return createSyncService({ makeStore: (c, p) => makeStore(c, p, {}, { fetchFn: server.fetchFn }), stampStore: null,
    storage: { async get(k) { const out = {}; if (Array.isArray(k)) for (const x of k) { if (held.has(x)) out[x] = structuredClone(held.get(x)); } else for (const [x, d] of Object.entries(k)) out[x] = held.has(x) ? structuredClone(held.get(x)) : d; return out; },
      async set(o) { for (const [x, v] of Object.entries(o)) held.set(x, structuredClone(v)); }, async remove(k) { for (const x of [].concat(k)) held.delete(x); } } }); };
  const place = (extra) => ({ connection: { service: 'cloud' }, place: { name: 'byPhil Cloud', mode: 'encrypted', direction: 'twoway', ...extra }, secret: {} });
  const empty = createFakeCloud(), first = await device(empty).add(place({ passphrase: suggest() }));
  assert.ok(first.newLibrary && first.root === 'kaivo-sync' && empty.files.has('kaivo-sync/meta.json'));
  const before = createFakeCloud(), w = suggest();
  await device(before).add(place({ passphrase: w, root: 'aish-sync' }));
  const second = device(before);
  const asked = await second.test(place({ root: 'kaivo-sync' }));
  assert.ok(asked.ok && asked.existing && asked.root === 'aish-sync', JSON.stringify(asked));
  const joined = await second.add(place({ passphrase: w, ackBackup: true, root: 'kaivo-sync' }));
  assert.ok(!joined.newLibrary && joined.root === 'aish-sync' && ![...before.files.keys()].some((k) => k.startsWith('kaivo-sync/')), 'no second library beside the first');
  assert.equal((await device(before).test(place({ root: 'backup' }))).root, 'backup', 'a folder of one’s own stays');
}
// starting over: everything goes (asked again until it is empty), this device forgets its places, a new library has new words
{
  const held = new Map(), cloudy = createFakeCloud();
  const own = createSyncService({ makeStore: (c, p) => makeStore(c, p, {}, { fetchFn: cloudy.fetchFn, getToken: async () => 'session' }), stampStore: null,
    storage: { async get(k) { const out = {}; if (Array.isArray(k)) for (const x of k) { if (held.has(x)) out[x] = structuredClone(held.get(x)); } else for (const [x, d] of Object.entries(k)) out[x] = held.has(x) ? structuredClone(held.get(x)) : d; return out; },
      async set(o) { for (const [x, v] of Object.entries(o)) held.set(x, structuredClone(v)); }, async remove(k) { for (const x of [].concat(k)) held.delete(x); } } });
  const lost = suggest(), place = (extra) => ({ connection: { service: 'cloud' }, place: { name: 'byPhil Cloud', mode: 'encrypted', direction: 'twoway', ...extra }, secret: {} });
  await own.add(place({ passphrase: lost }));
  await own.add(place({ passphrase: suggest(), root: 'backup', direction: 'push' }));
  assert.equal(cloudy.files.size, 2);
  const refused = await cloudy.fetchFn('https://api.byphil.eu/v1/cloud', { method: 'DELETE', headers: { authorization: 'Bearer session' }, body: '{}' });
  assert.ok(refused.status === 400 && cloudy.files.size === 2, 'nothing goes without the confirmation');
  cloudy.state.pass = false; cloudy.state.token = 'other';
  await assert.rejects(own.deleteCloud());
  assert.deepEqual((await own.placesNow()).map((p) => p.enabled), [true, true], 'a deletion that did not happen leaves the places as they were');
  cloudy.state.token = 'session'; cloudy.state.pass = true; cloudy.state.keeps = 1;
  cloudy.log.length = 0;
  assert.equal(await own.deleteCloud(), 2);
  assert.ok(cloudy.files.size === 0 && cloudy.log.filter((l) => l.startsWith('DELETE /v1/cloud ')).length === 2, 'asked again until it was empty');
  assert.deepEqual(await own.placesNow(), []);
  const fresh = await own.add(place({ passphrase: suggest() }));
  assert.ok(fresh.newLibrary && cloudy.files.has('kaivo-sync/meta.json'));
}
// several files in one request: planned by number and size, the bytes kept as they are, an older server asked one by one
{
  const { batchesOf, BATCH_FILES, BATCH_BYTES } = await imp('modules/syncEngine.js');
  const sizes = { a: 1, b: 1, c: 9, d: 1, e: 0, f: 4, g: 4 };
  assert.deepEqual(batchesOf(['a', 'b', 'c', 'd', 'e', 'f', 'g'], (n) => sizes[n], 2, 5), [['a', 'b'], ['c'], ['d'], ['e'], ['f'], ['g']]);
  assert.deepEqual(batchesOf(Array.from({ length: BATCH_FILES + 2 }, (_, i) => i), () => 10).map((p) => p.length), [BATCH_FILES, 2]);
  assert.ok(BATCH_BYTES <= 4 * 1024 * 1024, 'within what the server answers');
  const f = createFakeCloud(), s = createCloudStore({ root: 'kaivo-sync' }, { getToken: async () => 'session', fetchFn: f.fetchFn });
  const odd = new Uint8Array([1, 0, 10, 13, 255, ...new Array(40).fill(7)]), two = new Uint8Array(30); two[0] = 1;
  const a = await s.put('r/one', odd), b = await s.put('r/two', two);
  const got = await s.getMany(['r/one', 'r/none', 'r/two']);
  assert.deepEqual([...got.get('r/one').bytes], [...odd]);
  assert.deepEqual([got.get('r/one').etag, got.get('r/two').etag, got.get('r/none')], [a.etag, b.etag, null]);
  f.state.answerBytes = 50;
  assert.deepEqual([...(await s.getMany(['r/one', 'r/two'])).keys()], ['r/one'], 'what did not fit is not in the answer');
  f.state.noBatch = true;
  assert.equal(await s.getMany(['r/one']), null);
}
// the settings screen offers it to a signed-in account only, and asks nothing while signed out
{
  const { readCloudState } = await imp('modules/syncView.js');
  const asked = createFakeCloud();
  globalThis.chrome = { storage: { local: { get: (k, cb) => cb({}) } } };
  assert.deepEqual(await readCloudState({ fetchFn: asked.fetchFn }), { available: false, pass: false, why: 'signedOut' });
  assert.equal(asked.log.length, 0);
  globalThis.chrome = { storage: { local: { get: (k, cb) => cb({ [SK.token]: 'session' }) } } };
  assert.deepEqual(await readCloudState({ fetchFn: asked.fetchFn }), { available: true, pass: true });
  assert.deepEqual(await readCloudState({ fetchFn: createFakeCloud({ available: false }).fetchFn }), { available: false, pass: false, why: 'off' });
  assert.deepEqual(await readCloudState({ fetchFn: async () => { throw new Error('offline'); } }), { available: false, pass: false, why: 'unreachable' });
  assert.equal((await readCloudState({ fetchFn: createFakeCloud({ token: 'another' }).fetchFn })).why, 'signedOut');
}
console.log('TEST 310 OK');
process.exit(0);
