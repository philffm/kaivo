// "Notes" by source: books, articles, pages and what has no source, each with its entries one by one; entries say where they are from.
import assert from 'assert';
import { setup, imp } from './harness.mjs';
const { store, w } = setup({});
globalThis.document = w.document; globalThis.window = w;
const mem = {};
Object.defineProperty(w, 'localStorage', { value: { getItem: (k) => (k in mem ? mem[k] : null), setItem: (k, v) => { mem[k] = String(v); } }, configurable: true });
const { SK, noteRecKey } = await imp('modules/storageKeys.js');
const V = await imp('modules/notesView.js');

const book = { id: 'f1', title: 'The Trial', authors: 'Franz Kafka' };
const mark = (id, day, more = {}) => ({ id, url: 'https://books.invalid/f1', text: 'passage ' + id, type: 'user', timestamp: `2026-11-${day}T10:00:00Z`, book, ...more });
const passages = [mark('kb_late', '08', { chapter: 'Ten' }), mark('kb_early', '02', { chapter: 'One' }), ...[3, 4, 5, 6, 7].map((n) => mark('kb_' + n, '0' + n))];
const onPage = { id: 'h_page', url: 'https://example.org/saved', text: 'on a saved article', type: 'ghost', timestamp: '2026-11-20T10:00:00Z' };
const unsaved = { id: 'h_loose', url: 'https://www.loose.example/read', text: 'on a page that is not saved', type: 'user', timestamp: '2026-11-01T10:00:00Z' };
const notes = [{ id: 'n_book', kind: 'note', text: 'about the book', created: '2026-11-09T10:00:00Z', url: 'https://books.invalid/f1', title: 'The Trial' },
    { id: 'n_free', kind: 'note', text: 'on its own', created: '2026-11-25T10:00:00Z' }];
const comments = { kb_early: { id: 'c_kb_early', kind: 'comment', highlightId: 'kb_early', text: 'typed on the reader', readerText: 'typed on the reader' },
    kb_late: { id: 'c_kb_late', kind: 'comment', highlightId: 'kb_late', text: 'changed in the browser', readerText: 'as it was' } };
const articles = [{ id: 'a1', url: 'https://example.org/saved', title: 'Saved article' }];

const stream = V.buildStream({ notes, comments, highlights: [...passages, onPage, unsaved], articles });
const byId = (id) => stream.find((i) => i.id === id);
assert.equal(byId('kb_early').fromReader, true); assert.equal(byId('kb_late').fromReader, undefined, 'edited since: no longer the reader\'s words');
assert.equal(byId('kb_early').chapter, 'One');
const groups = V.groupBySource(stream);
assert.deepEqual(groups.map((g) => g.key), ['a1', 'book:f1', 'page:https://www.loose.example/read', V.FREE], 'newest source first, no source last');
assert.deepEqual(groups[1].items.map((i) => i.id), ['n_book', 'kb_early', 'kb_3', 'kb_4', 'kb_5', 'kb_6', 'kb_7', 'kb_late'], 'the note about it, then the book front to back');

store[SK.annotations] = [...passages, onPage, unsaved]; store[SK.articlesIndex] = articles;
store[SK.notesIndex] = [...notes, ...Object.values(comments)].map((r) => ({ id: r.id, kind: r.kind }));
for (const r of [...notes, ...Object.values(comments)]) store[noteRecKey(r.id)] = r;
V.initNotesView({}); document.body.dataset.screen = 'notes'; V.onNotesScreenShown();
const wait = () => new Promise((r) => setTimeout(r, 120));
await wait();
const root = () => document.getElementById('notesRoot');
const button = (name, scope = root()) => [...scope.querySelectorAll('button')].find((b) => b.textContent.trim() === name);
const heads = () => [...root().querySelectorAll('.notes-src-head')];
const labels = () => [...root().querySelectorAll('.st-kind')].map((e) => e.textContent.trim().replace(/^[^A-Z]*/, ''));
// the filters are the tab bar of History and Feeds
const bar = root().querySelector('.notes-filters');
assert.ok(bar.classList.contains('tabbar')); assert.equal(bar.getAttribute('role'), 'tablist');
assert.equal(button('Everything', bar).getAttribute('aria-selected'), 'true');
button('AI', bar).click(); await wait();
assert.equal(button('AI', bar).getAttribute('aria-selected'), 'true'); assert.ok(button('AI', bar).classList.contains('on')); assert.equal(root().querySelectorAll('.st').length, 1);
button('Everything', bar).click(); await wait();
// by date is how it starts
assert.equal(heads().length, 0); assert.equal(button('By date').getAttribute('aria-checked'), 'true');
for (const l of ['From the book', 'Your note on the book', 'Your note', 'AI highlight', 'Highlight']) assert.ok(labels().includes(l), l);
assert.equal(root().querySelectorAll('.st-reader').length, 1); assert.match(root().querySelector('.st-reader').textContent, /Your note from the reader.*typed on the reader/s);
button('By source').click(); await wait();
assert.equal(mem['aish.notesArrange'], 'source', 'remembered');
assert.deepEqual(heads().map((h) => h.querySelector('strong').textContent), ['Saved article', 'The Trial', 'loose.example/read', 'Without a source']);
// the list: nothing is open, a press goes into the source
assert.equal(root().querySelectorAll('.st').length, 0, 'no source starts open');
assert.deepEqual(heads().map((h) => h.hasAttribute('aria-expanded')), [false, false, false, false], 'rows that lead somewhere, not folds');
const back = () => root().querySelector('.notes-src-back');
heads()[0].click(); await wait();
assert.equal(heads().length, 0); assert.equal(root().querySelector('.notes-src-name').textContent, 'Saved article');
assert.equal(root().querySelectorAll('.st').length, 1); assert.ok(button('Open the page'));
assert.equal(root().querySelector('.st .st-src'), null, 'the page names the source');
assert.equal(document.activeElement, back(), 'the way back has the keyboard');
back().click(); await wait();
assert.equal(heads().length, 4); assert.equal(document.activeElement, heads()[0], 'back on the row it came from');
heads()[1].click(); await wait();
assert.equal(root().querySelectorAll('.st').length, 8, 'the book, whole');
assert.match(root().querySelectorAll('.st-when')[1].textContent, /^One · /, 'chapter and date: the note about the book, then its first passage');
assert.match(root().querySelector('.notes-target').textContent, /The Trial/, 'what is written below is about this book');
assert.ok(button('Add a note on this book'));
// the filters narrow the page; the page stays
button('Notes', root().querySelector('.notes-filters')).click(); await wait();
assert.equal(root().querySelector('.notes-src-name').textContent, 'The Trial'); assert.equal(root().querySelectorAll('.st').length, 1, 'the note about the book alone');
button('Everything', root().querySelector('.notes-filters')).click(); await wait();
back().click(); await wait();
// a search narrows the list
const search = document.getElementById('notesSearch');
const type = async (v) => { search.value = v; search.dispatchEvent(new w.Event('input')); await new Promise((r) => setTimeout(r, 260)); };
await type('not saved');
assert.equal(heads().length, 1); assert.equal(root().querySelectorAll('.st').length, 0);
await type('');
heads()[1].click(); await wait();
button('By date').click(); await wait();
assert.equal(heads().length, 0); assert.equal(back(), null);
button('By source').click(); await wait();
assert.equal(heads().length, 4, 'back in the list');
// one field searches and writes: matches while typing, the whole list (and a hint) when there is none
const field = document.getElementById('notesInput'), hint = () => root().parentElement.querySelector('#notesComposer .notes-hint').textContent;
const write = async (v) => { field.value = v; field.dispatchEvent(new w.Event('input')); await new Promise((r) => setTimeout(r, 260)); };
assert(root().querySelector('.notes-bar').hidden, 'no second field above the list');
(await imp('modules/shortcuts.js')).applySearchHints(document); assert.equal(field.placeholder, 'Search or write a note…');
await write('not saved');
assert.equal(heads().length, 1); assert.match(hint(), /^1 matching/);
await write('not saved #idea');
assert.match(hint(), /^1 matching/, 'tags are not searched for');
await write('something nobody wrote yet');
assert.equal(heads().length, 4, 'the list stays'); assert.match(hint(), /^Nothing on this yet/); assert(!root().querySelector('.notes-empty'));
await write('first line\nsecond line');
assert.equal(heads().length, 4); assert.match(hint(), /^End with #tags/, 'writing, not searching');
await write('not saved');
field.dispatchEvent(new w.KeyboardEvent('keydown', { key: 'Escape', bubbles: true })); await wait();
assert.equal(field.value, ''); assert.equal(heads().length, 4); assert.match(hint(), /^End with #tags/);
await write('a thought of my own #idea');
document.querySelector('#notesComposer .notes-add').click(); await wait(); await new Promise((r) => setTimeout(r, 300));
assert.equal(field.value, ''); assert.match(hint(), /^End with #tags/); assert.equal(heads().length, 4, 'saved under "Without a source", which was there');
console.log('ok: notes by source');
process.exit(0);
