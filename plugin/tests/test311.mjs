// byPhil Cloud in Settings → Backup & sync: asked for a library when it is chosen, before any words are suggested.
import assert from 'assert';
import { setup, imp } from './harness.mjs';
import { createFakeCloud } from './fakeCloud.mjs';
const { store, w } = setup({});
globalThis.document = w.document; globalThis.window = w;
const cloud = createFakeCloud(); globalThis.fetch = cloud.fetchFn;
const { SK } = await imp('modules/storageKeys.js');
store[SK.token] = 'session';
const V = await imp('modules/syncView.js');
const wait = (ms = 60) => new Promise((r) => setTimeout(r, ms));
const until = async (fn, ms = 30000) => { const t = Date.now(); while (Date.now() - t < ms) { try { if (fn()) return; } catch (_) { /* not yet */ } await wait(30); } assert.fail('not reached: ' + fn); };
const $ = (id) => document.getElementById(id);
const root = () => $('syncSettings');
const text = () => root().textContent.replace(/\s+/g, ' ');
const click = (el) => el.dispatchEvent(new w.MouseEvent('click', { bubbles: true }));
const byText = (sel, t) => [...root().querySelectorAll(sel)].find((e) => e.textContent.includes(t));
const choose = async () => { await until(() => byText('.settings-row', 'No server to set up')); click(byText('.settings-row', 'byPhil Cloud')); };
document.getElementById('settingsPanel-sync').hidden = false;

V.initSyncView(); await until(() => byText('button', 'Sync my devices'));
click(byText('button', 'Sync my devices')); await choose();
// an empty cloud: six words to save, one button, nothing to try first
await until(() => $('syncWords'));
assert.equal($('syncWords').textContent.split(' ').length, 6);
assert.ok(byText('button', 'Connect') && !byText('button', 'Test connection') && !$('syncName') && !$('syncRoot'));

// a library is there (made on another device): its own screen, no new words, and the way out for lost ones
cloud.files.set('aish-sync/meta.json',   // one from before the rename
 { body: new TextEncoder().encode(JSON.stringify({ aish: 'sync/1', mode: 'encrypted', salt: 'c2FsdA==', check: 'Y2hlY2s=', iterations: 1000 })), etag: 'e1' });
click(byText('button', 'Backup & sync')); await until(() => byText('.settings-row', 'Sync my devices'));
click(byText('.settings-row', 'Sync my devices')); await choose();
await until(() => /A library is already here/.test(text()));
assert.ok($('syncPassphrase') && !$('syncWords') && !byText('button', 'Test connection'));
assert.ok(byText('button', 'Delete everything in byPhil Cloud') && !byText('button', 'Use another folder'));
const yes = () => [...root().querySelectorAll('button')].find((b) => b.textContent === 'Delete everything');   // not the link that asks
click(byText('button', 'Delete everything in byPhil Cloud')); await until(yes);
assert.equal(cloud.files.size, 1, 'asked first');
click(yes());
await until(() => $('syncWords'));
assert.equal(cloud.files.size, 0);
assert.match(text(), /These are new words/);
assert.ok(!(SK.syncPlaces in store) || !store[SK.syncPlaces].length);
// started over: the new library goes where new ones go
click(byText('button', 'Connect')); await until(() => (store[SK.syncPlaces] || []).length === 1);
assert.equal(store[SK.syncPlaces][0].root, 'kaivo-sync');
assert.ok(cloud.files.has('kaivo-sync/meta.json') && !cloud.files.has('aish-sync/meta.json'));
console.log('TEST 311 OK'); process.exit(0);
