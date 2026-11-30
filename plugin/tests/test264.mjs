// Article sections: Summary · Ask · Source · Links · Notes as folded rows above the article's text. Rows open on their own, what is open stays
// open for the next article, Links shows once links are found (with a count), read-aloud/contents open the row they need.
import { setup, imp, tick } from './harness.mjs'; import assert from 'assert';
const { store, w } = setup({});
const d = w.document;
globalThis.MutationObserver = w.MutationObserver; globalThis.IntersectionObserver = globalThis.IntersectionObserver || class { observe(){} disconnect(){} }; globalThis.ResizeObserver = globalThis.ResizeObserver || class { observe(){} disconnect(){} };
const iso = new Date().toISOString();
const withLinks = { id: 'a1', url: 'https://news.example/story', title: 'Story', timestamp: iso, summary: '<p>The short version.</p>', tags: [],
  content: '<p>According to <a href="https://study.example/paper">a new study</a>, sleep helps.</p><h2>Part one</h2><p>Body one.</p><p>See <a href="https://other.example/x">this report</a> too.</p>' };
const noLinks = { id: 'a2', url: 'https://news.example/two', title: 'Two', timestamp: iso, summary: '<p>Second.</p>', tags: [], content: '<p>Plain text only.</p>' };
store['articles:index'] = [withLinks, noLinks].map(({ content, ...x }) => x);
const am = await imp('modules/articleManager.js');
am.initArticleManager({ showToast() {}, showScreen() {} });

const head = (n) => d.querySelector(`.detail-head[data-tab="${n}"]`);
const row = (n) => head(n).closest('.detail-sec');
const panel = (n) => d.getElementById('detailPanel' + n[0].toUpperCase() + n.slice(1));
const shown = () => ['summary', 'ask', 'source', 'links', 'notes'].filter(n => !row(n).hidden && !panel(n).hidden);

await am.showArticleDetail({ ...withLinks }); await tick(150);
assert.deepEqual(shown(), [], 'every section starts folded');
assert(!panel('article').hidden && panel('article').textContent.includes('Body one.'), 'the article stands below them, never folded');
assert(head('summary').compareDocumentPosition(panel('article')) & w.Node.DOCUMENT_POSITION_FOLLOWING, 'summary above the text');
assert(!row('links').hidden && head('links').querySelector('.detail-tab-n').textContent === '2', 'links found: their row, with the number');
assert.deepEqual([...d.querySelectorAll('.detail-head')].map((h) => h.dataset.tab), ['summary', 'ask', 'source', 'links', 'notes']);
assert(row('source').querySelector('.paper-row .source-card') && !d.querySelector('.article-detail-card > .paper-row'), 'the source card has its own row, not a box above');
head('source').click(); assert.deepEqual(shown(), ['source']); head('source').click();
head('summary').click();
assert.deepEqual(shown(), ['summary']); assert.equal(head('summary').getAttribute('aria-expanded'), 'true');
head('notes').click(); assert.deepEqual(shown(), ['summary', 'notes'], 'rows open on their own');
head('summary').click(); assert.deepEqual(shown(), ['notes'], 'and fold again');

// what is open stays open for the next article
head('links').click();
await am.showArticleDetail({ ...noLinks }); await tick(150);
assert.deepEqual(shown(), ['notes'], 'notes still open');
assert(row('links').hidden, 'no links → no Links row');
await am.showArticleDetail({ ...withLinks }); await tick(150);
assert.deepEqual(shown(), ['links', 'notes'], 'Links open again once they are found');

// opened for its summary (the bubble after summarising, the feed): the summary stands open, without changing what is remembered
await am.openArticleInHistory({ ...noLinks }); await tick(150);
assert(shown().includes('summary'));
await am.showArticleDetail({ ...noLinks }); await tick(150);
assert(!shown().includes('summary'), 'only that time');

// contents / read-aloud open the row a heading lives in; the article's own headings are always there
await am.showArticleDetail({ ...withLinks }); await tick(150);
const rt = await imp('modules/readingTools.js');
const heads = rt.collectHeadings(d.getElementById('articleDetailContent'));
assert(heads.some(h => h.text === 'Part one'), 'headings of the article are in the contents');
assert(!heads.some(h => /^(Summary|Notes|Links|Ask|Source)\s*\d*$/.test(h.text)), 'the row heads are no contents entries: ' + heads.map(h => h.text).join());
console.log('TEST 264 OK'); process.exit(0);
