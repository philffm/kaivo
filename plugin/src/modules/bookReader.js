// modules/bookReader.js — a book of the library, opened to be read: one chapter at a time over the whole page. The chapter is
// built anew from the elements named here, without the book's styles, scripts, links or outside pictures. Passages are marked
// like in the article view; highlights of the same book from a reader or a briefing are drawn where their text stands.
import { T } from './feedI18n.js';
import { SK } from './storageKeys.js';
import { BOOK_HOST } from './pageKey.js';
import { readChapters } from './epubBook.js';
import { createHighlightStore } from './highlightStore.js';
import { createReaderHighlights, paintAll, selectionIn } from './readerHighlights.js';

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

/** card = the book's card; file() → Blob of the EPUB. Resolves once the first chapter stands; throws when it cannot be read. */
export async function openBookReader(card, file, { storage = chrome.storage.local, tell = (m) => chrome.runtime.sendMessage(m, () => void chrome.runtime.lastError) } = {}) {
    const chapters = (await readChapters(await file())).filter((c) => c.body.textContent.trim() || c.body.getElementsByTagName('*').length);
    if (!chapters.length) throw Object.assign(new Error('empty'), { kind: 'notEpub' });
    const store = createHighlightStore({ storage });
    const page = BOOK_HOST + card.id, book = { id: card.id, title: card.title, authors: (card.authors || []).join(', ') };
    const annotations = (await store.forPage(page)).filter((h) => !h.dismissed);
    // a highlight made here says which book it belongs to, like one from a reader
    const marker = createReaderHighlights({ annotations, page, tell, store: { apply: (ops) => store.apply(ops.map((o) => (o.op === 'add' ? { ...o, hl: { ...o.hl, book } } : o))) } });
    const places = async () => (await new Promise((r) => storage.get({ [SK.bookPlaces]: {} }, r)))[SK.bookPlaces] || {};

    const view = el('div', 'book-reader'); view.setAttribute('role', 'dialog'); view.setAttribute('aria-modal', 'true'); view.setAttribute('aria-label', card.title);
    const scroll = el('div', 'book-scroll'); scroll.tabIndex = -1;
    const pick = el('select', 'book-chapters'); pick.setAttribute('aria-label', T('Contents'));
    chapters.forEach((c, i) => { const o = el('option', '', c.title || T('Chapter {n}', { n: i + 1 })); o.value = String(i); pick.append(o); });
    let at = 0, text = null, chosen = null, timer = 0;
    const act = button(T('Highlight'), 'button-primary btn-sm book-mark', async () => {
        const a = chosen; chosen = null; act.hidden = true;
        if (!a) return;
        if (a.remove !== undefined) await marker.remove(text, a.remove);
        else { await marker.add(text, a.range); window.getSelection()?.removeAllRanges(); }
    });
    act.hidden = true;
    act.addEventListener('mousedown', (e) => e.preventDefault());   // the selection stays until the click arrived
    const offer = (what) => { chosen = what; act.hidden = !what; if (what) act.textContent = what.remove !== undefined ? T('Remove highlight') : T('Highlight'); };
    // read now, written after: on closing the view is gone before the stored places have come back
    const keep = async () => { const now = { ch: at, top: Math.round(scroll.scrollTop) }, all = await places(); all[card.id] = now; storage.set({ [SK.bookPlaces]: all }); };
    function show(i, top = 0) {
        at = Math.max(0, Math.min(chapters.length - 1, i)); offer(null);
        text = chapterContent(chapters[at].body, chapters[at].picture || (() => null));
        text.addEventListener('click', (e) => { const mk = e.target.closest('mark[data-hl-n]'); if (mk && !selectionIn(text)) offer({ remove: Number(mk.dataset.hlN) }); });
        scroll.replaceChildren(text);
        paintAll([text], annotations.map((a) => (a._gone ? null : a)));
        pick.value = String(at); back.disabled = at === 0; on.disabled = at === chapters.length - 1;
        scroll.scrollTop = top;
    }
    const selected = () => { if (!text) return; const range = selectionIn(text); if (range) offer({ range: range.cloneRange() }); else if (chosen && chosen.range) offer(null); };
    const key = (e) => { if (e.key === 'Escape') { e.stopPropagation(); close(); } };
    function close() {
        clearTimeout(timer); keep();
        document.removeEventListener('selectionchange', selected); document.removeEventListener('keydown', key, true);
        view.remove();
    }
    const head = el('div', 'book-head'); head.append(button(T('Back'), 'button-secondary btn-sm', close), el('strong', 'book-title', card.title));
    const back = button('‹', 'button-secondary btn-sm', () => { show(at - 1); keep(); }); back.setAttribute('aria-label', T('Previous chapter'));
    const on = button('›', 'button-secondary btn-sm', () => { show(at + 1); keep(); }); on.setAttribute('aria-label', T('Next chapter'));
    const foot = el('div', 'book-foot'); foot.append(back, pick, on);
    pick.addEventListener('change', () => { show(Number(pick.value)); keep(); });
    scroll.addEventListener('scroll', () => { clearTimeout(timer); timer = setTimeout(keep, 400); }, { passive: true });
    view.append(head, scroll, act, foot);
    const was = (await places())[card.id] || { ch: 0, top: 0 };
    document.body.append(view);
    show(was.ch, was.top);
    document.addEventListener('selectionchange', selected); document.addEventListener('keydown', key, true);
    scroll.focus();
    return { close, show };
}
