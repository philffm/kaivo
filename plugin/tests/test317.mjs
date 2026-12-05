// The book reader's keys, page count and place in the text (modules/bookPaging.js), and the reader turning chapters.
import { setup, imp } from './harness.mjs'; import assert from 'assert';
const { w } = setup({});
globalThis.document = w.document;
const P = await imp('modules/bookPaging.js');
const key = (k, more = {}, mode = 'pages') => P.keyAction({ key: k, target: { tagName: 'DIV' }, ...more }, mode);
assert.deepEqual(['ArrowRight', 'ArrowLeft', ' ', 'PageDown', 'PageUp', 'Home', 'End', '[', ']', 't', 'n', '+', '=', '-', 'h', 'Escape'].map((k) => key(k)),
    ['next', 'prev', 'next', 'next', 'prev', 'start', 'end', 'prevChapter', 'nextChapter', 'contents', 'highlights', 'bigger', 'bigger', 'smaller', 'mark', 'close']);
assert.equal(key(' ', { shiftKey: true }), 'prev');
assert.deepEqual([' ', 'PageDown', 'Home', 'ArrowDown'].map((k) => key(k, {}, 'scroll')), [null, null, null, null], 'scrolling keeps the browser’s own keys');
assert.equal(key('ArrowRight', {}, 'scroll'), 'next');
for (const held of ['metaKey', 'ctrlKey', 'altKey']) assert.equal(key('t', { [held]: true }), null);
assert.equal(key('ArrowRight', { target: { tagName: 'SELECT' } }), null); assert.equal(key('Escape', { target: { tagName: 'SELECT' } }), 'close');
assert.equal(key(' ', { target: { tagName: 'BUTTON' } }), null, 'Space presses a button');

assert.deepEqual([P.pageCount(600, 600, 40), P.pageCount(1240, 600, 40), P.pageCount(1500, 600, 40), P.pageCount(0, 600, 40)], [1, 2, 3, 1]);
const box = w.document.createElement('div'); box.innerHTML = '<p>abc<mark>def</mark></p>\n<p>ghij</p>';
const map = P.textMap(box);
assert.equal(map.length, 11);
assert.deepEqual([P.pointAt(map, 4).node.nodeValue, P.pointAt(map, 4).offset, P.pointAt(map, 11)], ['def', 1, null]);
assert.equal(P.placeOf(map, box.querySelector('mark').firstChild), 3);
// pages of four characters; the line break (6) takes no room
const probe = (n) => (n === 6 ? null : n);
for (let from = 0; from <= 11; from++) assert.equal(P.firstReached(11, probe, (n) => n >= from), from === 6 ? 7 : from, 'from ' + from);
assert.equal(P.firstReached(11, () => null, () => true), 0);

// the reader itself, as far as it goes without layout
w.getSelection = () => null; globalThis.window = w; globalThis.getComputedStyle = w.getComputedStyle.bind(w);
const { openBookReader } = await imp('modules/bookReader.js');
const zlib = await import('node:zlib');
function zip(files) {
    const local = [], dir = []; let at = 0;
    for (const [name, content] of files) {
        const raw = Buffer.from(content), data = zlib.deflateRawSync(raw), n = Buffer.from(name);
        const h = Buffer.alloc(30); h.writeUInt32LE(0x04034b50, 0); h.writeUInt16LE(8, 8); h.writeUInt32LE(data.length, 18); h.writeUInt32LE(raw.length, 22); h.writeUInt16LE(n.length, 26);
        const c = Buffer.alloc(46); c.writeUInt32LE(0x02014b50, 0); c.writeUInt16LE(8, 10); c.writeUInt32LE(data.length, 20); c.writeUInt32LE(raw.length, 24); c.writeUInt16LE(n.length, 28); c.writeUInt32LE(at, 42);
        local.push(h, n, data); dir.push(c, n); at += 30 + n.length + data.length;
    }
    const d = Buffer.concat(dir), e = Buffer.alloc(22); e.writeUInt32LE(0x06054b50, 0); e.writeUInt16LE(files.length, 8); e.writeUInt16LE(files.length, 10); e.writeUInt32LE(d.length, 12); e.writeUInt32LE(at, 16);
    return new Blob([Buffer.concat([...local, d, e])]);
}
const page = (h) => `<?xml version="1.0"?><html xmlns="http://www.w3.org/1999/xhtml"><head><title>t</title></head><body><h1>${h}</h1><p>Words about ${h}.</p></body></html>`;
const epub = zip([['META-INF/container.xml', '<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="b.opf"/></rootfiles></container>'],
    ['b.opf', '<package xmlns="http://www.idpf.org/2007/opf"><manifest><item id="a" href="one.xhtml" media-type="application/xhtml+xml"/><item id="b" href="two.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="a"/><itemref idref="b"/></spine></package>'],
    ['one.xhtml', page('One')], ['two.xhtml', page('Two')]]);
globalThis.DOMParser = w.DOMParser;
const kept = {}, storage = { get: (d, cb) => cb({ ...d, ...kept }), set: (o) => Object.assign(kept, o) };
const marks = [{ id: 'h1', url: 'https://books.invalid/x', text: 'Words about Two', type: 'user' }];
let closed = 0;
await openBookReader({ id: 'x', title: 'Wells', authors: [] }, async () => epub, { storage, highlights: { forPage: async () => marks, apply: async () => ({ removed: [] }) }, onClose: () => closed++ });
const q = (s) => w.document.querySelector(s), h1 = () => q('.book-text h1').textContent;
const press = (k) => w.document.dispatchEvent(new w.KeyboardEvent('keydown', { key: k, bubbles: true }));
const later = () => new Promise((r) => setTimeout(r, 10));
assert.equal(q('.book-reader').dataset.mode, 'pages');
press('ArrowRight'); await later(); assert.equal(h1(), 'Two', 'past the last page: the next chapter');
press('['); await later(); assert.equal(h1(), 'One');
press('n'); assert.equal(q('.book-panel').hidden, false); assert.equal(w.document.querySelectorAll('.book-entry').length, 1);
q('.book-entry').click(); await later(); assert.equal(h1(), 'Two', 'a highlight leads to its chapter');
assert(q('.book-panel').hidden, 'where there is no room beside the text, the panel closes'); press('t'); assert.equal(q('.book-panel').dataset.side, 'contents'); assert.equal(q('.book-entry[aria-current]').textContent, 'Two');
press('Escape'); assert(q('.book-panel').hidden && q('.book-reader'), 'Escape closes the panel first');
press('+'); [...w.document.querySelectorAll('.book-menu button[data-field="mode"]')][1].click(); await later();
assert.equal(q('.book-reader').dataset.mode, 'scroll');
press('Escape'); await later();
assert.equal(q('.book-reader'), null); assert.equal(closed, 1);
assert.deepEqual([kept['books:places'].x.ch, kept['reader:prefs'].mode, kept['reader:prefs'].size], [1, 'scroll', 3]);
// the look is kept for articles and books alike, not beside the places
await openBookReader({ id: 'x', title: 'Wells', authors: [] }, async () => epub, { storage, highlights: { forPage: async () => [], apply: async () => ({ removed: [] }) } });
q('button[data-field="ground"][data-value="paper"]').click(); q('button[data-field="face"][data-value="easy"]').click(); await later();
assert.deepEqual([q('.book-reader').dataset.ground, q('.book-reader').dataset.face, kept['reader:prefs'].ground, kept['reader:prefs'].face], ['paper', 'easy', 'paper', 'easy']);
assert.equal(q('button[data-field="ground"][data-value="paper"]').getAttribute('aria-pressed'), 'true');
assert(!('_view' in kept['books:places']));

// what the reader chose before the look was shared stays chosen after places are kept without it
{
    const old = { 'books:places': { _view: { mode: 'scroll', size: 1 } }, 'reader:prefs': { size: 3, face: 'serif' } };
    const st = { get: (d, cb) => cb({ ...d, ...old }), set: (o) => Object.assign(old, o) };
    for (const time of ['first', 'second']) {
        let gone = false;
        await openBookReader({ id: 'y', title: 'Wells', authors: [] }, async () => epub, { storage: st, highlights: { forPage: async () => [], apply: async () => ({ removed: [] }) }, onClose: () => { gone = true; } });
        const view = w.document.querySelector('.book-reader');
        assert.equal(view.dataset.mode, 'scroll', time + ' opening keeps the old choice');
        press('Escape'); await later();
        assert(gone, 'closed'); assert.equal(old['books:places']._view, undefined); assert.equal(old['reader:prefs'].mode, 'scroll');
    }
}
// an app with bars of its own (the iPhone): it is told where the reader is, and asks for the lists and the look
{
    const mine = {}, st = { get: (d, cb) => cb({ ...d, ...mine }), set: (o) => Object.assign(mine, o) };
    const told = [], taps = [], added = []; let turns = 0, gone = false;
    const reader = await openBookReader({ id: 'z', title: 'Wells', authors: [], language: 'de' }, async () => epub, { storage: st, highlights: { forPage: async () => marks, apply: async (change) => { added.push(change); return { removed: [] }; } }, onClose: () => { gone = true; },
        host: { state: (now) => told.push(now), turned: () => turns++, tap: () => taps.push(1) } });
    const view = w.document.querySelector('.book-reader'), text = view.querySelector('.book-scroll');
    assert.deepEqual([view.dataset.host, text.lang, told.at(-1).chapter], ['app', 'de', 'One']);
    assert.deepEqual(reader.toc().map((c) => [c.title, c.current]), [['One', true], ['Two', false]]);
    assert.deepEqual(reader.marks(), [{ n: 0, text: 'Words about Two', chapter: 'Two' }]);
    // selected words: no button of ours, the app's menu asks for the highlight
    const words = text.querySelector('p').firstChild, range = w.document.createRange();
    range.setStart(words, 0); range.setEnd(words, 5);
    w.getSelection = () => ({ rangeCount: 1, isCollapsed: false, getRangeAt: () => range, removeAllRanges: () => {} });
    w.document.dispatchEvent(new w.Event('selectionchange'));
    assert.equal(view.querySelector('.book-mark').hidden, true, 'the app shows no button of the page at a selection');
    const before = added.length; reader.highlight(); await later();
    assert.equal(added.length, before + 1, 'the app’s menu marks the words');
    w.getSelection = () => null;
    reader.jump(0); assert.equal(told.at(-1).chapter, 'Two');
    reader.go(0); assert.equal(told.at(-1).chapter, 'One');
    reader.turn(1); assert(turns >= 1, 'a turned page is said');
    text.dispatchEvent(new w.MouseEvent('click', { bubbles: true, clientX: 0.5 })); assert.equal(taps.length, 1, 'a tap on bare text is the app’s');
    reader.look({ mode: 'scroll', ground: 'dark', face: 'sans', spacing: 'airy', size: 1 });
    assert.deepEqual([view.dataset.mode, view.dataset.ground, view.dataset.face], ['scroll', 'dark', 'sans']);
    reader.close(); await later(); assert(gone && mine['books:places'].z, 'closing keeps the place');
}

