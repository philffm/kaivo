// A highlight from a book on an e-reader (koreader/…/books.lua): "Notes" and the home page name the book and offer no page to open.
import assert from 'assert';
import { setup, imp } from './harness.mjs';
const { store, w } = setup({});
globalThis.document = w.document; globalThis.window = w;
const mem = {};
Object.defineProperty(w, 'localStorage', { value: { getItem: (k) => (k in mem ? mem[k] : null), setItem: (k, v) => { mem[k] = String(v); } }, configurable: true });
const { SK } = await imp('modules/storageKeys.js');
const V = await imp('modules/notesView.js');
const H = await imp('modules/homeWidgets.js');
const R = await imp('modules/highlightRecords.js');

const book = { id: 'f1ng3r', title: 'The Trial', authors: 'Franz Kafka' };
const raw = { id: 'kb_1', url: 'https://books.invalid/f1ng3r', text: 'Someone must have slandered Josef K., for one morning.', type: 'user', timestamp: '2026-11-02T10:00:00Z', source: 'koreader', book };
const kept = R.normalizeHighlight(raw);
assert.deepEqual(kept.book, book); assert.equal(kept.url, raw.url, 'the made-up address of the book is a page key as it is');

const stream = V.buildStream({ highlights: [raw], articles: [] });
assert.deepEqual(stream[0].book, book, 'a view of its own can filter by this');
assert.equal(stream[0].source.title, 'The Trial'); assert.equal(stream[0].source.site, 'Franz Kafka'); assert.ok(stream[0].source.book);
assert.deepEqual(V.filterStream(stream, { filter: 'books' }).map((i) => i.id), ['kb_1']);
assert.deepEqual(V.filterStream(stream, { filter: 'mine' }), [], 'passages of books are not under "Mine"');
// "Books" holds passages and notes about a book, nothing else; such a note is a note of yours too
const mixed = V.buildStream({ highlights: [raw, { id: 'h2', url: 'https://example.org/a', text: 'marked on a page', type: 'user', timestamp: '2026-11-01T10:00:00Z' }],
    notes: [{ id: 'n1', text: 'about the book', created: '2026-11-03T10:00:00Z', url: raw.url, title: 'The Trial' }, { id: 'n2', text: 'on its own', created: '2026-11-04T10:00:00Z' }] });
const ids = (filter) => V.filterStream(mixed, { filter }).map((i) => i.id);
assert.deepEqual(ids('books'), ['n1', 'kb_1']); assert.deepEqual(ids('mine'), ['h2']); assert.deepEqual(ids('notes'), ['n2', 'n1']);
assert.deepEqual(V.filterStream(stream, { q: 'kafka' }).map((i) => i.id), ['kb_1'], 'found by the author');
const group = V.groupByArticle(stream)[0];
assert.equal(group.title, 'The Trial'); assert.equal(group.key, 'book:f1ng3r');

const quote = await H.pickQuote([{ k: raw.url, n: 1 }], async () => [raw], () => 0);
assert.deepEqual(quote.book, book);

store[SK.annotations] = [raw]; store[SK.articlesIndex] = [];
V.initNotesView({}); document.body.dataset.screen = 'notes'; V.onNotesScreenShown();
await new Promise((r) => setTimeout(r, 80));
const card = document.querySelector('#notesRoot .st-user');
assert.ok(card, 'listed');
assert.equal(card.querySelector('.st-book').textContent.trim().replace(/^\S*\s*(?=The)/, ''), 'The Trial');
const wait = () => new Promise((r) => setTimeout(r, 120));
const root = () => document.getElementById('notesRoot');
const target = () => root().querySelector('.notes-target');
assert.ok(target().hidden, 'no book chosen');
let opened = 0; chrome.tabs = { create: () => { opened++; } };
// a tap on the book shows it alone, and what is written then is a note about it
card.querySelector('.st-book').click(); await wait();
assert.equal(opened, 0, 'there is no page to open');
assert.ok(!target().hidden); assert.match(target().textContent, /The Trial/);
const write = async (text) => { root().querySelector('#notesInput').value = text; root().querySelector('.notes-add').click(); await wait(); };
await write('Read the parable again #todo');
const note = Object.values(store).find((v) => v && v.kind === 'note');
assert.equal(note.url, raw.url); assert.equal(note.title, 'The Trial'); assert.deepEqual(note.tags, ['todo']);
assert.equal(root().querySelectorAll('.st').length, 2, 'the highlight and the note about the book');
assert.match(root().querySelector('.st-note .st-book').textContent, /The Trial/);
// chosen no more: a note is on its own again
root().querySelector('.st-note .st-book').click(); await wait();
assert.ok(target().hidden);
await write('On its own');
assert.ok(!Object.values(store).find((v) => v && v.text === 'On its own').url);
// the note stays with the book when its highlights are gone
const alone = V.buildStream({ notes: [{ id: 'n9', text: 'x', created: '2026-11-03T10:00:00Z', url: raw.url, title: 'The Trial' }], highlights: [] });
assert.equal(alone[0].source.id, 'book:f1ng3r'); assert.equal(alone[0].source.title, 'The Trial'); assert.ok(alone[0].source.book);
// the chip comes with the first book and goes with the last; a view that has nothing left falls back to everything
const chip = (name) => [...root().querySelectorAll('.notes-filters button')].find((b) => b.textContent === name);
assert.ok(!chip('Books').hidden);
chip('Books').click(); await wait();
assert.equal(chip('Books').getAttribute('aria-selected'), 'true');
assert.equal(root().querySelectorAll('.st').length, 2, 'the highlight and the note about the book');
store[SK.annotations] = []; for (const k of Object.keys(store)) if (store[k] && store[k].kind === 'note' && store[k].url) delete store[k];
V.onNotesScreenShown(); await wait();
assert.ok(chip('Books').hidden, 'no book, no view for books');
assert.equal(chip('Everything').getAttribute('aria-selected'), 'true'); assert.ok(chip('Everything').classList.contains('on')); assert.equal(chip('Everything').tabIndex, 0);
assert.equal(root().querySelectorAll('.st').length, 1, 'the note on its own');

// a video that is not saved does not borrow the name of another one
{
  const items = V.buildStream({ articles: [{ id: 'v1', url: 'https://www.youtube.com/watch?v=AAAAAAAAAAA', title: 'First video' }], highlights: [
    { id: 'a', url: 'https://www.youtube.com/watch?v=AAAAAAAAAAA', text: 'mine', type: 'ghost', timestamp: '2026-11-01T10:00:00Z' },
    { id: 'b', url: 'https://www.youtube.com/watch?v=BBBBBBBBBBB', text: 'other', type: 'ghost', timestamp: '2026-11-01T09:00:00Z' },
    { id: 'c', url: 'https://www.youtube.com/watch', text: 'unknown video', type: 'ghost', timestamp: '2026-11-01T08:00:00Z' }] });
  assert.deepStrictEqual(items.map((i) => i.source && i.source.title), ['First video', null, null]);
}
console.log('ok: highlights from books');
process.exit(0);
