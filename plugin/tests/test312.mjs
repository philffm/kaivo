// AI quotes that are not on the page word for word are recovered from their start; extracted text keeps its blocks apart.
import { setup, imp } from './harness.mjs'; import assert from 'assert';
const { w } = setup({}); const d = w.document;
const A = await imp('content/anchor.js');
d.body.innerHTML = '<article><h1>Why wells matter</h1><p>Most saved articles are never opened again. The real problem is not saving, it is finding the <em>one idea</em> you need three weeks later. Then it is gone.</p>'
  + '<p>People who read a lot forget a lot of it.</p><p>People who read a lot forget a lot, too.</p><ul><li>Save less</li><li>Revisit more</li></ul></article>';
const root = d.querySelector('article'); const idx = A.ancBuildIndex(root);
const sentence = 'The real problem is not saving, it is finding the one idea you need three weeks later.';
const changed = 'The real problem is not saving, it is finding the idea you need weeks later.';
assert.equal(A.ancQuoteUsable(idx, changed), null, 'the changed quote is not on the page');
assert.equal(A.ancRecoverQuote(idx, changed), sentence, 'the whole sentence of the page, across inline markup');
assert.equal(A.ancQuoteUsable(idx, A.ancRecoverQuote(idx, changed)), sentence);
assert.equal(A.ancRecoverQuote(idx, 'The real problem is elsewhere entirely'), null, 'too short a common start');
assert.equal(A.ancRecoverQuote(idx, 'People who read a lot remember more'), null, 'a start that occurs twice is not guessed');
assert.equal(A.ancRecoverQuote(idx, 'Nothing like this appears anywhere on this page'), null);
assert.equal(A.ancRecoverQuote(idx, 'Most saved articles are never read by anyone'), 'Most saved articles are never opened again.', 'stays inside its own sentence');
const lines = A.ancBlockText(root).split('\n').map(s => s.trim()).filter(Boolean);
assert.equal(lines[0], 'Why wells matter');
assert(lines[1].startsWith('Most saved') && lines[1].includes('the one idea you need'), 'inline markup stays in the line');
assert.deepEqual(lines.slice(-2), ['Save less', 'Revisit more']);
console.log('TEST 312 OK');
