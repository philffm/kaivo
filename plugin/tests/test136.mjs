// Read mode page (readerPage.html/js): sanitized text, summary + highlights, reading prefs persisted, missing article.
import { setup, imp, tick } from './harness.mjs'; import assert from 'assert'; import fs from 'fs';
const { store, w } = setup({});
const kept = {};   // the page's localStorage (the test page has none of its own)
Object.defineProperty(globalThis, 'localStorage', { configurable: true, value: { getItem: (k) => kept[k] ?? null, setItem: (k, v) => { kept[k] = String(v); }, removeItem: (k) => { delete kept[k]; } } });
const { SK, articleRecKey } = await imp('../src/modules/storageKeys.js');
const page = fs.readFileSync(new URL('../src/readerPage.html', import.meta.url), 'utf8');
assert(!/<script(?![^>]*\bsrc=)/i.test(page), 'no inline script (extension CSP)');
w.document.documentElement.innerHTML = page.replace(/^[\s\S]*?<html[^>]*>/i, '').replace(/<\/html>[\s\S]*$/i, '');
const url = 'https://example.com/post';
store[SK.annotations] = [{ url, text: 'important sentence here', type: 'user', timestamp: new Date().toISOString() }];
const art = { id: 'a1', url, title: 'Hello <b>World</b>', timestamp: new Date().toISOString(), summary: '<p>Short summary</p>', suggested: ['What stands here?'], suggestedAnswers: { 'What stands here?': 'A sentence.' }, content: '<h2>One</h2><p>An important sentence here and more.</p><h2>Two</h2><h3>Three</h3><script>alert(1)</script><img src="x" onerror="alert(1)"><a href="javascript:alert(1)">bad</a>' };
store['articles:index'] = [{ id: 'a1', url, title: art.title, timestamp: art.timestamp }];
store[articleRecKey('a1')] = art;
w.location.hash = '#id=a1';
await imp('../src/readerPage.js'); await tick(150);
const d = w.document;
const title = d.querySelector('.rp-title');
assert(title, 'article rendered');
assert.equal(title.textContent, 'Hello <b>World</b>', 'title is text, not markup');
assert(!/alert/.test(d.querySelector('.rp-content').innerHTML), 'script removed');
assert(!d.querySelector('[onerror]'), 'handlers removed');
assert(![...d.querySelectorAll('a')].some(a => /^javascript:/i.test(a.getAttribute('href') || '')), 'javascript: links removed');
assert(d.querySelector('.rp-content mark'), 'highlight marked in the text');
assert(d.querySelector('.rp-toc'), 'contents for 3+ headings');
d.getElementById('rpLarger').click(); d.querySelector('[data-theme="dark"]').click();
assert.equal(d.documentElement.dataset.rpTheme, 'dark');
assert.equal(store['reader:prefs'].size, 3); assert.equal(store['reader:prefs'].ground, 'dark');
// the summary is a row that folds open above the text; Ask is the next one
assert(!d.querySelector('[data-view]'), 'no view switch any more');
const sumHead = d.querySelector('.rp-summary .rp-fold-head'), sumBody = d.getElementById('rpSumBody');
assert(sumBody.hidden && sumHead.getAttribute('aria-expanded') === 'false' && /Short summary/.test(sumBody.textContent), 'folded at first');
assert(sumHead.compareDocumentPosition(d.querySelector('.rp-content')) & w.Node.DOCUMENT_POSITION_FOLLOWING, 'above the text');
sumHead.click(); assert(!sumBody.hidden && sumHead.getAttribute('aria-expanded') === 'true');
assert.deepEqual(JSON.parse(kept['aish.detailOpen']), ['summary'], 'remembered, in the memory the article view uses too');
assert(/\.rp-fold-head \.icon \{[^}]*width:[^}]*height:/.test(fs.readFileSync(new URL('../src/readerPage.css', import.meta.url), 'utf8')), 'the row icons have a size (an unsized svg is 150 px high)');
{   // where there is room, the rows stand to the right of the text (in the page's order they stay above it: narrow pages)
  const css = fs.readFileSync(new URL('../src/readerPage.css', import.meta.url), 'utf8');
  assert(/\.rp-side \{ grid-column: 2;/.test(css) && /> \.rp-content \{ grid-column: 1;/.test(css), 'text left, rows right');
}
{   // three rows of one kind, no heading of its own above the text, and the page's picture rule leaves our icons alone
  assert.deepEqual([...d.querySelectorAll('.rp-side > section')].map((e) => e.classList.contains('rp-fold') && !!e.querySelector('.rp-fold-head')), [true, true, true], 'summary, ask, contents');
  assert(!d.querySelector('.rp-sec'), 'no "Original content" heading');
  const css = fs.readFileSync(new URL('../src/readerPage.css', import.meta.url), 'utf8');
  assert(!/\.rp-page svg \{|\.rp-page svg,/.test(css) && /\.rp-page svg:not\(\.icon\)/.test(css), 'icons keep their size');
  assert(!/\.rp-summary[^{]*\{[^}]*(background|border)/.test(css), 'the summary row looks like the others');
}
{   // Close, the last button of the bar, leads to the home page in the same tab
  const gone = []; const open = w.open; globalThis.window.open = (u, target) => gone.push([u, target]); chrome.runtime.getURL = chrome.runtime.getURL || ((p) => p);
  const close = d.getElementById('rpClose'); assert(close && close.getAttribute('aria-label') === 'Close' && close.parentElement.lastElementChild === close);
  close.click(); assert(gone.length === 1 && /home\.html$/.test(gone[0][0]) && gone[0][1] === '_self', JSON.stringify(gone));
  globalThis.window.open = open;
}
const askHead = d.querySelector('.rp-ask .rp-fold-head'); assert(askHead && d.getElementById('rpAskBody').hidden);
d.getElementById('rpAskItem').click(); await tick(200);
assert(!d.getElementById('rpAskBody').hidden && d.getElementById('rpAskBody').children.length > 0, 'the menu opens the Ask row and builds the question box');
{   // a question does not rebuild the page: the same nodes, the summary folded as the reader left it
  sumHead.click(); assert(sumBody.hidden, 'folded by the reader');
  const text = d.querySelector('.rp-content'), side = d.querySelector('.rp-side'), askRowEl = d.querySelector('.rp-ask');
  const input = d.querySelector('.rp-ask .ask-form input');
  const chip = d.querySelector('.rp-ask .ask-chip'); assert(chip && /What stands here/.test(chip.textContent), 'a suggestion with its answer');
  globalThis.window.scrollTo = () => assert.fail('nothing moves the page');
  chip.click(); await tick(250);
  assert(/A sentence\./.test(d.querySelector('.rp-ask .ask-thread').textContent), 'answered in place');
  assert(/A sentence\./.test(sumBody.textContent) && /Short summary/.test(sumBody.textContent), 'the first answer is pinned: it joins the summary, in the same row');
  d.querySelector('.rp-ask .chat-pin').click(); await tick(250);
  assert(!/A sentence\./.test(sumBody.textContent) && sumBody.hidden && sumBody.isConnected, 'unpinned: it leaves the summary again');
  assert(d.querySelector('.rp-content') === text && d.querySelector('.rp-side') === side && d.querySelector('.rp-ask') === askRowEl && d.querySelector('.rp-summary .rp-fold-head') === sumHead, 'nothing was rebuilt');
  assert(sumBody.hidden, 'the summary stays folded'); assert(input.isConnected);
}
assert(!/render\(\); window\.scrollTo/.test(fs.readFileSync(new URL('../src/readerPage.js', import.meta.url), 'utf8')), 'no redraw after an answer');
console.log('TEST 136 OK');
