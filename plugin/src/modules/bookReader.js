// modules/bookReader.js — a book of the library, opened to be read: one chapter at a time over the whole page, in pages side
// by side or as one scrolling column. The chapter is built anew from the elements named here, without the book's styles,
// scripts, links or outside pictures. Passages are marked like in the article view; highlights of the same book from a reader
// or a briefing are drawn where their text stands. Keys, page counting and the place in the text: bookPaging.js.
import { T } from './feedI18n.js';
import { SK } from './storageKeys.js';
import { BOOK_HOST } from './pageKey.js';
import { readChapters } from './epubBook.js';
import { createHighlightStore } from './highlightStore.js';
import { createReaderHighlights, paintAll, selectionIn } from './readerHighlights.js';
import { SIZES, cleanLook } from './readerLook.js';
import { keyAction, pageCount, textMap, pointAt, placeOf, firstReached } from './bookPaging.js';
import { bp } from './breakpoints.js';

const KEEP = new Set(['h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'p', 'div', 'blockquote', 'ul', 'ol', 'li', 'em', 'strong', 'i', 'b', 'u', 'sup', 'sub', 'br', 'hr', 'span', 'table', 'tbody', 'thead', 'tr', 'td', 'th', 'pre', 'code', 'figure', 'figcaption', 'dl', 'dt', 'dd']);
const AS = { section: 'div', article: 'div', header: 'div', footer: 'div', aside: 'div', nav: 'div', main: 'div', center: 'div', a: 'span' };
const DROP = new Set(['script', 'style', 'link', 'meta', 'iframe', 'object', 'embed', 'form', 'input', 'button', 'video', 'audio', 'template', 'noscript', 'head', 'title']);

/** A copy of the chapter in this page's document. picture(href) → data address or null. */
export function chapterContent(body, picture, doc = document) {
    const copy = (from, to) => {
        for (const node of from.childNodes) {
            if (node.nodeType === 3) { to.append(doc.createTextNode(node.nodeValue)); continue; }
            if (node.nodeType !== 1) continue;
            const name = String(node.localName || '').toLowerCase();
            if (DROP.has(name)) continue;
            if (name === 'img' || name === 'image') {
                const href = node.getAttribute('src') || node.getAttribute('href') || node.getAttribute('xlink:href') || '';
                const img = doc.createElement('img'); img.alt = node.getAttribute('alt') || '';
                to.append(img);
                Promise.resolve(picture(href)).then((src) => { if (src) img.src = src; else img.remove(); }).catch(() => img.remove());
                continue;
            }
            const tag = KEEP.has(name) ? name : AS[name];
            if (!tag) { copy(node, to); continue; }
            const el = doc.createElement(tag); to.append(el); copy(node, el);
        }
    };
    const out = doc.createElement('div'); out.className = 'book-text';
    copy(body, out);
    return out;
}

const el = (tag, cls, text) => { const n = document.createElement(tag); if (cls) n.className = cls; if (text) n.textContent = text; return n; };
const button = (label, cls, on) => { const b = el('button', cls, label); b.type = 'button'; b.addEventListener('click', on); return b; };

const VIEW = '_view';   // in the stored places of earlier versions: { mode, size }
const PER_MINUTE = 1200;   // characters read in a minute
const ICONS = {
    contents: 'M4 6h16M4 12h16M4 18h10',
    highlights: 'M4 20h16M6 16l1-4L16 3l4 4-9 9-5 1z',
};
function iconButton(name, label, on) {
    const b = button('', 'button-secondary btn-sm book-tool', on); b.setAttribute('aria-label', label); b.title = label;
    const ns = 'http://www.w3.org/2000/svg', svg = document.createElementNS(ns, 'svg'), path = document.createElementNS(ns, 'path');
    for (const [k, v] of Object.entries({ viewBox: '0 0 24 24', width: 18, height: 18, fill: 'none', stroke: 'currentColor', 'stroke-width': 2, 'stroke-linecap': 'round', 'stroke-linejoin': 'round', 'aria-hidden': 'true' })) svg.setAttribute(k, v);
    path.setAttribute('d', ICONS[name]); svg.append(path); b.append(svg);
    return b;
}
const plain = (s) => String(s || '').replace(/­/g, '').replace(/\s+/g, ' ').trim();

/** card = the book's card; file() → Blob of the EPUB. Resolves once the first chapter stands; throws when it cannot be read.
 * highlights: { forPage, apply } where they are not kept in `storage` (the iOS app); readOnly: marks are shown, none made;
 * onClose: after the view is gone and the place is kept; sizes: the app's own ladder of text sizes (px);
 * host: an app with bars and menus of its own (the iPhone): this view then shows the text and a line under it, tells
 * host.state() where the reader is, host.turned() when a page was turned and host.tap() when the text was only tapped.
 * Such an app offers highlighting in its own menu at a selection (highlight() of the answer). */
export async function openBookReader(card, file, { storage = globalThis.chrome?.storage?.local, tell = (m) => chrome.runtime.sendMessage(m, () => void chrome.runtime.lastError), highlights = null, readOnly = false, onClose = () => {}, sizes: ladder = SIZES, host = null } = {}) {
    const chapters = (await readChapters(await file())).filter((c) => c.body.textContent.trim() || c.body.getElementsByTagName('*').length);
    if (!chapters.length) throw Object.assign(new Error('empty'), { kind: 'notEpub' });
    const store = highlights || createHighlightStore({ storage });
    const page = BOOK_HOST + card.id, book = { id: card.id, title: card.title, authors: (card.authors || []).join(', ') };
    const annotations = (await store.forPage(page)).filter((h) => !h.dismissed);
    // a highlight made here says which book it belongs to, like one from a reader
    const marker = createReaderHighlights({ annotations, page, tell, store: { apply: (ops) => store.apply(ops.map((o) => (o.op === 'add' ? { ...o, hl: { ...o.hl, book } } : o))) } });
    const read = async (key) => (await new Promise((r) => storage.get({ [key]: null }, r)))[key];
    const places = async () => (await read(SK.bookPlaces)) || {};
    const kept = await places();
    // the look is shared with the articles; what the book reader kept beside its places before counts until one is stored
    const prefs = cleanLook(await read(SK.readerLook), kept[VIEW], ladder);
    // taken into the look at once: keeping a place drops the old record
    if (kept[VIEW]) storage.set({ [SK.readerLook]: { ...prefs } });
    const titleOf = (i) => chapters[i].title || T('Chapter {n}', { n: i + 1 });
    const lengths = chapters.map((c) => c.body.textContent.length), whole = lengths.reduce((a, b) => a + b, 0) || 1;

    const view = el('div', 'book-reader'); view.setAttribute('role', 'dialog'); view.setAttribute('aria-modal', 'true'); view.setAttribute('aria-label', card.title); view.tabIndex = -1;
    if (host) view.dataset.host = 'app';
    const scroll = el('div', 'book-scroll'); scroll.tabIndex = -1;
    if (card.language) scroll.lang = card.language;   // words are broken at the ends of lines by its rules
    const sheet = el('div', 'book-page'); scroll.append(sheet);
    // `place`: characters of the chapter before what is at the top of the page; `leaf`: the page shown, of `leaves`
    let at = 0, text = null, map = null, place = 0, tail = false, laid = 0, leaf = 0, leaves = 1, step = 0, chosen = null, timer = 0, side = null;

    const act = button(T('Highlight'), 'button-primary btn-sm book-mark', async () => {
        const a = chosen; chosen = null; act.hidden = true;
        if (!a) return;
        if (a.remove !== undefined) await marker.remove(text, a.remove);
        else { await marker.add(text, a.range); window.getSelection()?.removeAllRanges(); }
        map = textMap(text);
        if (side === 'highlights') fillPanel();
    });
    act.hidden = true;
    act.addEventListener('mousedown', (e) => e.preventDefault());   // the selection stays until the click arrived
    act.addEventListener('touchend', (e) => { e.preventDefault(); act.click(); });   // a phone drops the selection on the way to a click
    const offer = (what) => { if (readOnly) what = null; chosen = what; act.hidden = !what || !!(host && what.range); if (what) act.textContent = what.remove !== undefined ? T('Remove highlight') : T('Highlight'); };
    // read now, written after: on closing the view is gone before the stored places have come back
    const keep = async () => { const now = { ch: at, at: place }, all = await places(); all[card.id] = now; delete all[VIEW]; storage.set({ [SK.bookPlaces]: all }); };
    const keepLook = () => storage.set({ [SK.readerLook]: { ...prefs } });
    /** Face, line spacing and page colour are the style sheet's; the size is a number it takes. */
    function dress() {
        Object.assign(view.dataset, { face: prefs.face, spacing: prefs.spacing, ground: prefs.ground });
        view.style.setProperty('--book-size', ladder[prefs.size] + 'px');
    }

    // ── where things are on the page ──
    const paged = () => prefs.mode !== 'scroll';
    /** The box of the character at `n`, or null for one that takes no room. */
    function boxAt(n) {
        const p = pointAt(map, n); if (!p) return null;
        const r = document.createRange(); r.setStart(p.node, p.offset); r.setEnd(p.node, p.offset + 1);
        const box = r.getClientRects?.()[0];
        return box && box.height ? box : null;
    }
    const leafOf = (box) => (step ? Math.floor((box.left - text.getBoundingClientRect().left + 1) / step) : 0);
    function leafAt(n) { for (let i = n; i < map.length; i++) { const box = boxAt(i); if (box) return leafOf(box); } return n > 0 ? leaves - 1 : 0; }
    const startOfLeaf = (l) => (l <= 0 ? 0 : firstReached(map.length, boxAt, (box) => leafOf(box) >= l));
    /** The reader scrolled by hand, away from where the text was laid. */
    const moved = () => Math.abs(scroll.scrollTop - laid) > 2;
    const topPlace = () => { if (scroll.scrollTop < 2) return 0; const top = scroll.getBoundingClientRect().top; return firstReached(map.length, boxAt, (box) => box.bottom > top + 1); };

    function turnTo(l) {
        leaf = Math.max(0, Math.min(leaves - 1, l));
        text.style.transform = leaf ? `translateX(${-leaf * step}px)` : '';
    }
    /** How wide all columns are together. WebKit on iOS 26 leaves the columns beyond the first out of scrollWidth (a chapter
     * then counted as one page, the rest of it out of reach): the boxes of the text itself say where it ends. */
    function extentOf(node) {
        const range = document.createRange(); range.selectNodeContents(node);
        const left = node.getBoundingClientRect().left;
        return [...(range.getClientRects?.() || [])].reduce((most, r) => (r.width ? Math.max(most, r.right - left) : most), node.scrollWidth);
    }
    /** Sizes the pages to the window (or lets the column scroll) and shows `place` again. */
    function lay() {
        if (!text) return;
        view.dataset.mode = paged() ? 'pages' : 'scroll';
        dress();
        text.style.cssText = ''; sheet.style.cssText = ''; step = 0; leaves = 1; leaf = 0;
        if (paged()) {
            const css = getComputedStyle(scroll), px = (v) => parseFloat(v) || 0;
            const room = scroll.clientWidth - px(css.paddingLeft) - px(css.paddingRight), height = Math.max(0, scroll.clientHeight - px(css.paddingTop) - px(css.paddingBottom));
            if (room > 0 && height > 0) {
                const columns = room >= bp('split') ? 2 : 1, gap = columns === 2 ? 64 : 40, width = Math.floor(Math.min(room, columns === 2 ? 1100 : 640));
                sheet.style.width = width + 'px'; sheet.style.height = height + 'px';
                text.style.height = height + 'px'; text.style.columnCount = String(columns); text.style.columnGap = gap + 'px';
                view.style.setProperty('--book-page-h', height + 'px');
                step = width + gap;
                leaves = pageCount(extentOf(text), width, gap);
            }
            scroll.scrollTop = 0;
            turnTo(tail ? leaves - 1 : place ? leafAt(place) : 0);
            if (tail) place = startOfLeaf(leaf);
        } else if (tail) {
            scroll.scrollTop = scroll.scrollHeight;
            place = topPlace();
        } else {
            const box = place ? boxAt(place) : null;
            scroll.scrollTop = box ? Math.max(0, scroll.scrollTop + box.top - scroll.getBoundingClientRect().top - 8) : 0;
        }
        laid = scroll.scrollTop;
        status();
    }
    function status() {
        where.textContent = titleOf(at);
        const seen = paged() ? (leaf >= leaves - 1 ? lengths[at] : startOfLeaf(leaf + 1)) : place;
        const share = Math.min(100, Math.round((lengths.slice(0, at).reduce((a, b) => a + b, 0) + seen) / whole * 100));
        fill.style.width = share + '%';
        count.textContent = (paged() ? T('Page {n} of {total}', { n: leaf + 1, total: leaves }) + ' · ' : '') + share + ' %';
        left.textContent = T('{n} min left in chapter', { n: Math.max(1, Math.round((lengths[at] - (paged() ? startOfLeaf(leaf) : place)) / PER_MINUTE)) });
        const first = at === 0 && (paged() ? leaf === 0 : scroll.scrollTop < 2), last = at === chapters.length - 1 && (paged() ? leaf >= leaves - 1 : scroll.scrollTop + scroll.clientHeight >= scroll.scrollHeight - 2);
        back.disabled = first; on.disabled = last;
        host?.state({ chapter: titleOf(at), share, page: paged() ? leaf + 1 : 0, pages: paged() ? leaves : 0 });
    }
    /** to: { place } in the chapter, or { end: true } for its last page. */
    function show(i, to = {}) {
        at = Math.max(0, Math.min(chapters.length - 1, i)); offer(null);
        text = chapterContent(chapters[at].body, chapters[at].picture || (() => null));
        const mine = text;
        text.addEventListener('click', (e) => { const mk = e.target.closest('mark[data-hl-n]'); if (mk && !selectionIn(text)) offer({ remove: Number(mk.dataset.hlN) }); });
        // a picture that arrives moves the pages that follow it
        text.addEventListener('load', () => { if (text === mine) lay(); }, true);
        sheet.replaceChildren(text);
        paintAll([text], annotations.map((a) => (a._gone ? null : a)));
        map = textMap(text);
        place = Math.max(0, Math.min(map.length - 1, to.place || 0));
        tail = !!to.end;   // stays so until the reader moves: a picture that arrives late adds pages before the end
        lay();
        if (side === 'contents') fillPanel();
    }
    function turn(by) {
        offer(null); tail = false; host?.turned();
        if (!paged()) {
            const edge = by > 0 ? scroll.scrollTop + scroll.clientHeight >= scroll.scrollHeight - 2 : scroll.scrollTop < 2;
            if (!edge) { scroll.scrollTop += by * Math.round(scroll.clientHeight * 0.9); laid = scroll.scrollTop; place = topPlace(); status(); keep(); return; }
        } else if (leaf + by >= 0 && leaf + by < leaves) {
            window.getSelection?.()?.removeAllRanges();
            turnTo(leaf + by); place = startOfLeaf(leaf); status(); keep(); return;
        }
        if (at + by < 0 || at + by >= chapters.length) return;
        show(at + by, by < 0 ? { end: true } : {}); keep();
    }
    const chapter = (i) => { if (i >= 0 && i < chapters.length) { show(i); keep(); } };

    // ── beside the text: the contents, the highlights, how to read ──
    const panel = el('aside', 'book-panel'); panel.hidden = true;
    const menu = el('div', 'book-menu'); menu.hidden = true;
    /** The chapter that holds a highlight, and its words there. */
    const chapterOf = (a) => { const words = plain((a.quote && a.quote.exact) || a.text); return chapters.findIndex((c) => plain(c.body.textContent).includes(words)); };
    function jump(n) {
        const i = chapterOf(annotations[n]);
        if (i >= 0 && i !== at) show(i);
        const mk = text.querySelector(`mark[data-hl-n="${n}"]`);
        if (!mk) return;
        tail = false; place = placeOf(map, mk.firstChild); lay(); keep();
    }
    function fillPanel() {
        panel.setAttribute('aria-label', side === 'contents' ? T('Contents') : T('Highlights'));
        panel.dataset.side = side;
        const list = el('ul', 'book-list');
        if (side === 'contents') {
            chapters.forEach((_, i) => { const li = el('li'), b = button(titleOf(i), 'book-entry', () => { chapter(i); if (narrow()) toggle(null); }); if (i === at) b.setAttribute('aria-current', 'true'); li.append(b); list.append(li); });
        } else {
            annotations.forEach((a, n) => { if (a._gone) return; const li = el('li'), i = chapterOf(a), b = button('', 'book-entry', () => { jump(n); if (narrow()) toggle(null); }); b.append(el('span', 'book-entry-text', a.text), el('span', 'book-entry-where', i < 0 ? '' : titleOf(i))); li.append(b); list.append(li); });
        }
        const title = el('strong', 'book-panel-title', side === 'contents' ? T('Contents') : T('Highlights'));
        panel.replaceChildren(title, list.childElementCount ? list : el('p', 'book-panel-empty', T('No highlights yet.')));
    }
    const narrow = () => view.clientWidth < bp('split');
    // where the keyboard rests: the column that scrolls by the browser's own keys, or the reader around the pages
    const rest = () => (paged() ? view : scroll).focus();
    function toggle(name) {
        side = name && side !== name ? name : null; menu.hidden = true;
        panel.hidden = !side;
        if (side) fillPanel();
        contents.setAttribute('aria-expanded', String(side === 'contents')); marksButton.setAttribute('aria-expanded', String(side === 'highlights'));
        lay();
    }
    function resize(by) {
        const next = Math.max(0, Math.min(ladder.length - 1, prefs.size + by));
        if (next === prefs.size) return;
        prefs.size = next; lay(); keepLook(); keep();
    }
    function set(field, value) { prefs[field] = value; press(); lay(); keepLook(); keep(); }
    /** The buttons of the menu show what is chosen. */
    function press() {
        const now = { ...prefs, mode: paged() ? 'pages' : 'scroll' };
        for (const b of menu.querySelectorAll('button[data-field]')) b.setAttribute('aria-pressed', String(b.dataset.value === now[b.dataset.field]));
    }
    /** One row of the menu: the choices of one field. */
    function choices(field, label, list) {
        const row = el('div', 'book-menu-row'); row.setAttribute('role', 'group'); row.setAttribute('aria-label', label);
        for (const [value, name] of list) { const b = button(name, 'button-secondary btn-sm', () => { set(field, value); if (field === 'mode') rest(); }); Object.assign(b.dataset, { field, value }); row.append(b); }
        return row;
    }
    const sizes = el('div', 'book-menu-row'); sizes.setAttribute('role', 'group'); sizes.setAttribute('aria-label', T('Text size'));
    const smaller = button('A', 'button-secondary btn-sm book-smaller', () => resize(-1)); smaller.setAttribute('aria-label', T('Smaller text'));
    const bigger = button('A', 'button-secondary btn-sm book-bigger', () => resize(1)); bigger.setAttribute('aria-label', T('Larger text'));
    sizes.append(smaller, bigger);
    menu.append(choices('mode', T('Appearance'), [['pages', T('Pages')], ['scroll', T('Scroll')]]), sizes,
        choices('face', T('Font'), [['serif', 'Serif'], ['sans', 'Sans'], ['easy', T('Easy to read')]]),
        choices('spacing', T('Line spacing'), [['tight', T('Tight')], ['normal', T('Normal')], ['airy', T('Airy')]]),
        choices('ground', T('Background'), [['auto', T('Auto')], ['paper', T('Sepia')], ['white', T('White')], ['dark', T('Dark')]]));
    press();

    const selected = () => { if (!text) return; const range = selectionIn(text); if (range) offer({ range: range.cloneRange() }); else if (chosen && chosen.range) offer(null); };
    const key = (e) => {
        const action = keyAction(e, paged() ? 'pages' : 'scroll');
        if (!action || (action === 'mark' && !chosen)) return;
        e.preventDefault(); e.stopPropagation();
        if (action === 'close') { if (!menu.hidden) menu.hidden = true; else if (side) { toggle(null); rest(); } else close(); }
        else if (action === 'next') turn(1);
        else if (action === 'prev') turn(-1);
        else if (action === 'prevChapter') chapter(at - 1);
        else if (action === 'nextChapter') chapter(at + 1);
        else if (action === 'start') { tail = false; place = 0; lay(); keep(); }
        else if (action === 'end') { tail = true; lay(); keep(); }
        else if (action === 'contents') toggle('contents');
        else if (action === 'highlights') toggle('highlights');
        else if (action === 'bigger') resize(1);
        else if (action === 'smaller') resize(-1);
        else if (action === 'mark') act.click();
    };
    // a tap near an edge or a swipe turns the page; a selection, a mark and a button keep their own meaning
    let held = false, touch = null, swiped = false, rolled = 0, wait = 0;
    scroll.addEventListener('pointerdown', () => { held = !!selectionIn(text) || !!chosen || !menu.hidden; menu.hidden = true; });
    scroll.addEventListener('click', (e) => {
        if (held || swiped || selectionIn(text) || e.target.closest('mark, button')) return;
        const box = scroll.getBoundingClientRect(), x = (e.clientX - box.left) / (box.width || 1);
        if (paged() && x < 0.25) turn(-1); else if (paged() && x > 0.75) turn(1); else host?.tap();
    });
    scroll.addEventListener('touchstart', (e) => { swiped = false; const t = e.touches[0]; touch = e.touches.length === 1 ? { x: t.clientX, y: t.clientY, when: Date.now() } : null; }, { passive: true });
    scroll.addEventListener('touchend', (e) => {
        const t = e.changedTouches[0]; if (!paged() || !touch || selectionIn(text)) return;
        const dx = t.clientX - touch.x, dy = t.clientY - touch.y;
        if (Math.abs(dx) > 50 && Math.abs(dx) > Math.abs(dy) * 1.5 && Date.now() - touch.when < 600) { swiped = true; turn(dx < 0 ? 1 : -1); }
    }, { passive: true });
    scroll.addEventListener('wheel', (e) => {
        if (!paged()) return;
        rolled += Math.abs(e.deltaX) > Math.abs(e.deltaY) ? e.deltaX : e.deltaY;
        if (Date.now() < wait) { rolled = 0; return; }
        if (Math.abs(rolled) < 40) return;
        const by = rolled > 0 ? 1 : -1; rolled = 0; wait = Date.now() + 400; turn(by);
    }, { passive: true });
    scroll.addEventListener('scroll', () => { if (paged()) return; clearTimeout(timer); timer = setTimeout(() => { if (!moved()) return status(); tail = false; laid = scroll.scrollTop; place = topPlace(); status(); keep(); }, 200); }, { passive: true });

    const watch = typeof ResizeObserver === 'function' ? new ResizeObserver(() => { const now = scroll.clientWidth + 'x' + scroll.clientHeight; if (now !== sized) { sized = now; lay(); } }) : null;
    let sized = '';
    function close() {
        if (!paged() && text && moved()) place = topPlace();
        clearTimeout(timer); keep().then(onClose, onClose); watch?.disconnect();
        document.removeEventListener('selectionchange', selected); document.removeEventListener('keydown', key, true);
        view.remove();
    }

    const head = el('div', 'book-head');
    const names = el('div', 'book-names'), where = el('span', 'book-chapter'); names.append(el('strong', 'book-title', card.title), where);
    const contents = iconButton('contents', T('Contents'), () => toggle('contents'));
    const marksButton = iconButton('highlights', T('Highlights'), () => toggle('highlights'));
    const aa = button('Aa', 'button-secondary btn-sm book-tool', () => { menu.hidden = !menu.hidden; }); aa.setAttribute('aria-label', T('Appearance'));
    head.append(button(T('Back'), 'button-secondary btn-sm', close), names, contents, marksButton, aa);
    const progress = el('div', 'book-progress'), fill = el('span'); progress.append(fill); progress.setAttribute('aria-hidden', 'true');
    const middle = el('div', 'book-body'), stage = el('div', 'book-stage'); stage.append(scroll, act); middle.append(panel, stage, menu);
    const back = button('‹', 'button-secondary btn-sm', () => turn(-1)); back.setAttribute('aria-label', T('Previous page'));
    const on = button('›', 'button-secondary btn-sm', () => turn(1)); on.setAttribute('aria-label', T('Next page'));
    const count = el('span', 'book-count'), left = el('span', 'book-left'), tally = el('div', 'book-tally'); tally.append(count, left);
    const foot = el('div', 'book-foot'); foot.append(back, tally, on);
    view.append(head, progress, middle, foot);
    const was = kept[card.id] || {};
    document.body.append(view);
    show(was.ch || 0, { place: was.at || 0 });
    sized = scroll.clientWidth + 'x' + scroll.clientHeight; watch?.observe(scroll);
    document.fonts?.ready?.then(() => { if (view.isConnected) lay(); });
    document.addEventListener('selectionchange', selected); document.addEventListener('keydown', key, true);
    rest();
    /** For a host's own bars and menus: what they list, where they lead, and the look they chose. */
    const toc = () => chapters.map((_, i) => ({ i, title: titleOf(i), current: i === at }));
    const marks = () => annotations.flatMap((a, n) => { if (a._gone) return []; const i = chapterOf(a); return [{ n, text: String(a.text || ''), chapter: i < 0 ? '' : titleOf(i) }]; });
    function look(next) {
        if (!view.isConnected) return;
        if (!paged() && moved()) place = topPlace(); else if (paged() && step) place = startOfLeaf(leaf);
        tail = false;
        if (next) Object.assign(prefs, cleanLook(next, undefined, ladder));
        press(); lay(); keep();
    }
    /** The selected words, marked: an app offers this in the system's menu at the selection. */
    function highlight() { selected(); if (chosen?.range) act.click(); }
    return { close, show, turn, go: chapter, jump, toc, marks, look, highlight };
}
