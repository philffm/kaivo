// One look for articles and books (modules/readerLook.js): the older records are read, and the book reader keeps it.
import { setup, imp } from './harness.mjs'; import assert from 'assert';
setup({});
const L = await imp('modules/readerLook.js');
assert.deepEqual(L.cleanLook(null), { size: 2, face: 'serif', spacing: 'normal', ground: 'auto', mode: '' });
// the read mode page's record of before
assert.deepEqual(L.cleanLook({ size: 4, font: 'sans', theme: 'sepia' }), { size: 4, face: 'sans', spacing: 'normal', ground: 'paper', mode: '' });
assert.equal(L.cleanLook({ theme: 'light' }).ground, 'white');
for (const theme of ['auto', 'light', 'sepia', 'dark']) assert.equal(L.themeOfGround(L.cleanLook({ theme }).ground), theme);
// what the book reader kept beside its places counts only where the record says nothing
assert.deepEqual([L.cleanLook(null, { mode: 'scroll', size: 5 }).mode, L.cleanLook(null, { mode: 'scroll', size: 5 }).size], ['scroll', 5]);
assert.deepEqual([L.cleanLook({ size: 1, mode: 'pages' }, { mode: 'scroll', size: 5 }).mode, L.cleanLook({ size: 1 }, { size: 5 }).size], ['pages', 1]);
assert.deepEqual(L.cleanLook({ size: 99, face: 'comic', spacing: 7, ground: 'red', mode: 'x' }), L.DEFAULT_LOOK);
// another ladder of sizes (the iPhone app's nine steps)
assert.equal(L.cleanLook({ size: 8 }, null, [1, 2, 3, 4, 5, 6, 7, 8, 9]).size, 8);
assert.equal(L.cleanLook({ dock: 480 }).dock, 480, 'the dock width stays');
console.log('test318 ok');
