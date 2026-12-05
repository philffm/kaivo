// A briefing about a book from title and authors alone; its quotes count only when they stand in the EPUB (modules/bookBrief.js).
import { setup, imp } from './harness.mjs'; import assert from 'assert';
import zlib from 'node:zlib';
const { w } = setup({});
globalThis.document = w.document;
const B = await imp('modules/epubBook.js');
const { briefPrompt, parseBrief, checkQuotes, makeBriefing, quoteHighlight } = await imp('modules/bookBrief.js');
const parser = new w.DOMParser();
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
const page = (h, p) => `<?xml version="1.0"?><html xmlns="http://www.w3.org/1999/xhtml"><head><title>t</title></head><body><h1>${h}</h1>${p}</body></html>`;
const epub = zip([
    ['META-INF/container.xml', '<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="b.opf"/></rootfiles></container>'],
    ['b.opf', '<package xmlns="http://www.idpf.org/2007/opf"><manifest><item id="n" href="nav.xhtml" properties="nav" media-type="application/xhtml+xml"/><item id="b" href="two.xhtml" media-type="application/xhtml+xml"/><item id="a" href="one.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="n"/><itemref idref="a"/><itemref idref="b"/></spine></package>'],
    ['nav.xhtml', page('Contents', '<p>nothing</p>')],
    ['one.xhtml', page('The first well', '<p>Water that is <em>never drawn</em> goes stale in the dark of the well.</p><p>So it goes.</p><p>Ask the water again.</p>')],
    ['two.xhtml', '<html><body><h2>The second well</h2><p>A bucket costs little and the thirst it ends is worth a great deal to anyone.<br><p>Ask the water again.</body></html>'],   // not well-formed
]);
const chapters = await B.readChapters(epub, { parser });
assert.deepEqual(chapters.map((c) => c.title), ['The first well', 'The second well'], 'reading order, without the contents page');

const q = checkQuotes(chapters, [
    '“Water that is never drawn goes stale in the dark of the well.”',
    'A bucket costs little and the thirst it ends is priceless to a king.',
    'The sea has never once been thirsty for anything.',
    'Ask the water again.',
]);
assert.deepEqual([q[0].found, q[0].chapter, q[0].text], [true, 'The first well', 'Water that is never drawn goes stale in the dark of the well.']);
assert(q[0].sel.exact && q[0].sel.prefix, 'anchored like a highlight of a page');
assert.deepEqual([q[1].found, q[1].chapter], [true, 'The second well']); assert(q[1].text.endsWith('worth a great deal to anyone.'), 'the book’s wording, not the model’s: ' + q[1].text);
assert.equal(q[2].found, false); assert.equal(q[3].found, false, 'a short line in two chapters is no one passage');

assert(q[1].close && !q[0].close, 'a differing wording is marked');
const loose = checkQuotes(chapters, [
    'Yet water which is never drawn goes stale, in the dark of a well!',
    'The thirst a bucket ends is worth a great deal, and it costs little.',
    'Water is a thing that the dark never lets anyone draw from a stale sea.',
]);
assert.deepEqual([loose[0].found, loose[0].close, loose[0].text], [true, true, 'Water that is never drawn goes stale in the dark of the well.'], 'other first words, other commas: the book’s sentence');
assert.equal(loose[2].found, false, 'the same words in another order are another sentence');
assert(!loose[1].found || loose[1].text.startsWith('A bucket'), 'never a passage that is not the one');
const de = parser.parseFromString('<html xmlns="http://www.w3.org/1999/xhtml"><body><p>Er wu\u00adßte, daß das Dorf nie wieder so still sein würde.</p></body></html>', 'application/xhtml+xml').getElementsByTagName('body')[0];
const [old] = checkQuotes([{ title: 'Eins', body: de }], ['Er wusste, dass das Dorf nie wieder so still sein würde.']);
assert(old.found && old.close && old.text.includes('Dorf'), 'old spelling and soft hyphens');
const card = { id: 'ab'.repeat(16), title: 'Wells', authors: ['Ada Quell', 'B. Rope'], language: 'de', cover: 'x' };
// a passage over paragraphs or list items whose wording differs a little: found as the book has it
{
    const parts = ['The bloated, sluggish feeling that results from efforts to keep up with the neighbours.', 'An epidemic of stress, overwork, waste and debt caused by the dogged pursuit of more.', 'An unsustainable addiction to economic growth.'];
    const claimed = `1. ${parts[0]} 2. ${parts[1].replace('dogged', 'hectic')} 3. ${parts[2]}`;
    for (const html of [parts.map((x) => `<p>${x}</p>`).join(''), '<ol>' + parts.map((x) => `<li>${x}</li>`).join('') + '</ol>']) {
        const body = parser.parseFromString(`<html xmlns="http://www.w3.org/1999/xhtml"><body><h2>Words</h2>${html}<p>Something else follows here.</p></body></html>`, 'application/xhtml+xml').getElementsByTagName('body')[0];
        const [r] = checkQuotes([{ title: 'W', body }], [claimed]);
        assert.deepEqual([r.found, r.close, r.text], [true, true, parts.join(' ')]);
    }
    // the same words strewn over pages are no passage
    const strewn = parser.parseFromString('<html xmlns="http://www.w3.org/1999/xhtml"><body>' + parts.join(' ').split(' ').map((x) => `<p>${x} and then a great many other things were said by all of them</p>`).join('') + '</body></html>', 'application/xhtml+xml').getElementsByTagName('body')[0];
    assert.equal(checkQuotes([{ title: 'S', body: strewn }], [claimed])[0].found, false);
}
const p = briefPrompt(card, 'English');
assert(p.system.includes('"de"') && p.system.includes('in English'));
assert.deepEqual(JSON.parse(p.user), { title: 'Wells', authors: card.authors, editionLanguage: 'de' }, 'nothing but title, authors, language is sent');
const { languageRule } = await imp('modules/languages.js');
assert(briefPrompt(card, 'French', languageRule('fr')).system.includes('Réponds uniquement en français.'), 'a German book is told about in the language of the reader');
assert(!p.system.includes('LANGUAGE RULE'));
assert.deepEqual(parseBrief('{"known": false}'), { known: false });
assert.equal(parseBrief('I think it is a nice book'), null);
const reply = '```json\n{"known":true,"tags":"category: Science, Brunnenbau = well digging, Wasser = water","about":"On wells.","ideas":["draw water"],"audience":"the thirsty","quotes":["Water that is never drawn goes stale in the dark of the well."]}\n```';
const made = await makeBriefing({ card, language: 'English', ask: async () => reply, chapters: async () => chapters, by: 'x', now: () => 7 });
assert.deepEqual([made.known, made.at, made.quotes[0].found], [true, 7, true]);
assert.deepEqual(made.tags, ['Science', 'Brunnenbau', 'Wasser'], 'topics as articles carry them');
assert.deepEqual(made.tagEn, { Brunnenbau: 'well digging', Wasser: 'water' });
assert(p.system.includes('category: X') && p.system.includes('topic tags in English'), 'the book is asked for its topics');
assert.deepEqual(parseBrief('{"known":true,"about":"x"}').tags, [], 'a reply without topics still counts');
const { narrowBooks } = await imp('modules/topicPair.js');
const { tagIdOf } = await imp('modules/graphGaps.js');
const { tagMatches } = await imp('modules/topicConcepts.js');
const shelfBooks = [{ id: 'a', title: 'Wells', authors: ['Quell'], briefing: made }, { id: 'b', title: 'Ropes', authors: [] }];
const left = (pick, text) => narrowBooks(shelfBooks, pick, text, tagIdOf, tagMatches).map((b) => b.id);
assert.deepEqual([left(null, ''), left({ mode: 'and', topics: ['Wasser'] }, ''), left({ mode: 'and', topics: ['Wasser', 'Sand'] }, ''), left({ mode: 'or', topics: ['Wasser', 'Sand'] }, '')], [['a', 'b'], ['a'], [], ['a']]);
assert.deepEqual([left(null, 'brunnen'), left(null, 'ropes'), left(null, 'quell')], [['a'], ['b'], ['a']]);
const unchecked = await makeBriefing({ card, language: 'English', ask: async () => reply, chapters: async () => { throw new Error('offline'); } });
assert.equal(unchecked.quotes[0].found, null);
let fetched = 0;
assert.equal((await makeBriefing({ card, language: 'English', ask: async () => '{"known":false}', chapters: async () => { fetched++; return []; } })).known, false); assert.equal(fetched, 0, 'no download for an unknown book');
await assert.rejects(makeBriefing({ card, language: 'English', ask: async () => 'nonsense', chapters: async () => [] }), (e) => e.kind === 'unread');

const hl = quoteHighlight(card, made.quotes[0], new Date(0));
assert(/^bb_[0-9a-f]{20}$/.test(hl.id) && hl.url === 'https://books.invalid/' + card.id && hl.type === 'user');
assert.deepEqual(hl.book, { id: card.id, title: 'Wells', authors: 'Ada Quell, B. Rope' });
const { normalizeHighlight } = await imp('modules/highlightRecords.js');
assert.deepEqual(normalizeHighlight(hl).book, hl.book);

// the briefing stays on the card
const C = await imp('modules/syncCrypto.js'), { createBookCloud } = await imp('modules/bookCloud.js');
const keys = await C.subKeys(new Uint8Array(32).fill(9)); const files = new Map();
const store = { list: async () => [], get: async (k) => (files.has(k) ? { bytes: files.get(k) } : null), put: async (k, b) => { files.set(k, new Uint8Array(b)); }, remove: async () => {} };
const cloud = createBookCloud({ open: async () => ({ store, keys }), read: async () => ({ id: card.id, size: 3, title: 'Wells', authors: [], language: 'de', cover: { bytes: new Uint8Array(1) } }), thumbnail: async () => 'data:image/jpeg;base64,AA==', now: () => 3 });
await cloud.add(new Blob(['epub']));
const after = await cloud.setBriefing(card.id, made);
assert.deepEqual([after.added, after.cover, after.briefing.about], [3, 'data:image/jpeg;base64,AA==', 'On wells.']);
assert.equal((await cloud.add(new Blob(['epub']))).card.briefing.about, 'On wells.', 'read back from the library');
await assert.rejects(cloud.setBriefing('cd'.repeat(16), made), (e) => e.kind === 'gone');

// the chapter shown to read: only plain elements, nothing that runs or loads from outside
const { chapterContent } = await imp('modules/bookReader.js');
const dirty = parser.parseFromString('<html xmlns="http://www.w3.org/1999/xhtml"><body><section onclick="x()"><h1 style="color:red">T</h1><script>alert(1)</script><p>Hi <a href="https://evil.example/">there</a></p><img src="https://evil.example/p.png" alt="a"/><iframe src="x"/></section></body></html>', 'application/xhtml+xml').getElementsByTagName('body')[0];
const clean = chapterContent(dirty, async (href) => (/^https?:/.test(href) ? null : 'data:image/png;base64,AA=='), w.document);
await new Promise((r) => setTimeout(r, 20));
assert.equal(clean.innerHTML, '<div><h1>T</h1><p>Hi <span>there</span></p></div>');
assert.equal(await chapters[0].picture('https://evil.example/p.png'), null);
