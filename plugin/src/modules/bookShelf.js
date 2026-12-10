// modules/bookShelf.js — files dropped anywhere into Kaivou, and the books above the Library list: an EPUB becomes a book,
// a PDF goes to Summarize. Books need a library sync; without one the shelf stays away.
import { T } from './feedI18n.js';
import { SK } from './storageKeys.js';
import { createSyncService } from './syncService.js';
import { makeStore } from './syncStores.js';
import { createBookCloud } from './bookCloud.js';
import { briefingView } from './bookBriefView.js';
import { openBookReader } from './bookReader.js';
import { followPick, narrowBooks } from './topicPair.js';
import { tagIdOf } from './graphGaps.js';
import { tagMatches, learnTagPairs } from './topicConcepts.js';
import { loadLexicon, saveLexicon } from './topicLexicon.js';
import { createBookStore, bookFile, keepBooks } from './bookStore.js';
import { storeBuild } from './storeBuild.js';
import { openItems, closeMenu } from './cardMenu.js';
import { confirmSheet } from './confirmSheet.js';
import { iconEl } from './icons.js';

/** What a dropped file is for: 'book', 'pdf' or ''. */
export const fileKind = (f) => (!f ? '' : /\.epub$/i.test(f.name || '') || f.type === 'application/epub+zip' ? 'book' : /\.pdf$/i.test(f.name || '') || f.type === 'application/pdf' ? 'pdf' : '');

/** Files from outside, dropped anywhere on this page (drags inside Kaivou carry no files). */
export function watchFileDrop(take, doc = document) {
    const hasFiles = (e) => !!e.dataTransfer && [...(e.dataTransfer.types || [])].includes('Files');
    const mark = (on) => doc.body.classList.toggle('drop-file', on);
    doc.addEventListener('dragover', (e) => { if (hasFiles(e)) { e.preventDefault(); mark(true); } });
    doc.addEventListener('dragleave', (e) => { if (!e.relatedTarget) mark(false); });
    doc.addEventListener('drop', (e) => {
        if (!hasFiles(e)) return;
        e.preventDefault(); e.stopPropagation(); mark(false);
        const file = e.dataTransfer.files && e.dataTransfer.files[0];
        if (file) take(file);
    }, true);
}

async function coverThumb({ bytes, type }) {
    const img = await createImageBitmap(new Blob([bytes], { type }));
    const w = 160, h = Math.max(1, Math.min(280, Math.round((img.height / img.width) * w)));
    const canvas = document.createElement('canvas'); canvas.width = w; canvas.height = h;
    canvas.getContext('2d').drawImage(img, 0, 0, w, h);
    return canvas.toDataURL('image/jpeg', 0.78);
}

/** The ••• menu of a chosen book: what is not reading it. here: its file is in this browser. */
export function bookMenuItems({ here, download, offload, keep, remove }) {
    return [
        { icon: 'download', label: T('Download'), run: download },
        { icon: 'laptop', label: here ? T('Remove from this browser') : T('Keep in this browser'), run: here ? offload : keep },
        { icon: 'trash-2', label: T('Delete'), danger: true, sep: true, run: remove },
    ];
}

const sizeText = (n) => (n < 1024 * 1024 ? Math.max(1, Math.round(n / 1024)) + ' KB' : (n / 1024 / 1024).toFixed(1) + ' MB');
function why(e) {
    if (e.kind === 'noLibrary') return T('Books need a library sync. Set one up in Settings first.');
    if (e.kind === 'locked') return T('This book is copy protected (DRM) and cannot be added.');
    if (e.kind === 'tooBig') return T('This book is too large (limit 15 MB).');
    if (e.kind === 'notEpub') return T('This file is not a readable EPUB.');
    if (e.status === 507) return T('There is no space left in your cloud.');
    if (e.kind === 'unread') return T('The answer could not be read. Try again.');
    if (e.kind === 'gone') return T('The file of this book is not in the library any more.');
    return T('That did not work: {reason}', { reason: e.message });
}

export function initBookShelf(ui, { attachPdf } = {}) {
    const svc = createSyncService({ storage: chrome.storage.local, makeStore });
    const cloud = createBookCloud({ open: () => svc.openLibrary(), thumbnail: coverThumb });
    const say = (m) => ui.showToast(m, 4500);
    const list = document.getElementById('articleList');
    const store = createBookStore();
    let here = new Set(), keeping = false;   // ids of the books whose file is in this browser
    const fileOf = async (id) => { const file = await bookFile(store, cloud, id); await look(); return file; };
    let books = [], known = {}, usable = false, busy = '', open = '', more = null;

    const shelf = document.createElement('section'); shelf.id = 'bookShelf'; shelf.className = 'book-shelf'; shelf.hidden = true; shelf.setAttribute('aria-label', T('Books'));
    if (list) list.before(shelf);

    const el = (tag, cls, text) => { const n = document.createElement(tag); if (cls) n.className = cls; if (text) n.textContent = text; return n; };
    const button = (label, cls, on) => { const b = el('button', cls, label); b.type = 'button'; b.addEventListener('click', on); return b; };

    // For now a feature one finds: nothing offers it. A book is added by dropping it into Kaivou, and only then (or when
    // the library already holds books) is there a shelf.
    const search = document.getElementById('searchInput');
    let pick = null;
    // the books the topics and the search leave; none left: the shelf makes room
    const listed = () => narrowBooks(books, pick, search?.value, tagIdOf, tagMatches);
    const away = () => !usable || !(busy || listed().length) || !list || list.style.display === 'none';
    // topics of books are taught like those of articles: one topic for its names in several languages
    async function learn() { await loadLexicon(); if (learnTagPairs(books.map((b) => b.briefing).filter(Boolean))) await saveLexicon(); }

    function render() {
        shelf.hidden = away();
        const row = el('div', 'book-row');
        if (busy) { const wait = el('span', 'book-wait', T('Adding…')); wait.title = busy; wait.setAttribute('role', 'status'); row.append(wait); }
        const shown = listed();
        for (const b of shown) {
            const item = button('', 'book-item', () => { open = open === b.id ? '' : b.id; render(); });
            item.title = [b.title, (b.authors || []).join(', ')].filter(Boolean).join(' · '); item.setAttribute('aria-expanded', String(open === b.id));
            item.append(coverOf(b));
            item.append(el('span', 'book-sr', item.title));
            row.append(item);
        }
        shelf.replaceChildren(row);
        const b = shown.find((x) => x.id === open);
        // an open menu goes with its book: the same button moves into the new card, else the menu closes with it
        if (more && more.id !== b?.id) { if (more.button.getAttribute('aria-expanded') === 'true') closeMenu(); more = null; }
        if (!b) return;
        const card = el('div', 'book-detail'), top = el('div', 'book-top'), art = el('div', 'book-art'), info = el('div', 'book-info');
        art.append(coverOf(b));
        const actions = el('div', 'book-actions');
        const ask = brief.action(b);
        actions.append(button(opening === b.id ? T('Opening the book…') : T('Open book'), 'button-primary btn-sm', () => read(b)),
            ...(ask ? [ask] : []), moreButton(b));
        info.append(el('strong', '', b.title), el('span', 'book-meta', [(b.authors || []).join(', '), sizeText(b.size)].filter(Boolean).join(' · ')),
            el('span', 'book-meta', here.has(b.id) ? T('In this browser') : T('Only in the cloud')), actions);
        top.append(art, info);
        card.append(top, brief.block(b)); shelf.append(card);
    }

    function coverOf(b) {
        if (!/^data:image\/jpeg;base64,/.test(b.cover || '')) return el('span', 'book-cover book-cover--plain', b.title.slice(0, 40));
        const img = el('img', 'book-cover'); img.src = b.cover; img.alt = ''; return img;
    }

    function moreButton(b) {
        if (more) return more.button;
        const m = button('', 'card-menu-btn', () => {
            if (m.getAttribute('aria-expanded') === 'true') { closeMenu(); return; }
            openItems(m, bookMenuItems({ here: here.has(b.id), download: () => download(b), offload: () => offload(b), keep: () => keep(b), remove: () => removeBook(b) }));
        });
        m.append(iconEl('ellipsis')); m.title = T('More actions'); m.setAttribute('aria-label', T('More actions'));
        m.setAttribute('aria-haspopup', 'menu'); m.setAttribute('aria-expanded', 'false');
        more = { id: b.id, button: m };
        return m;
    }

    async function look() { try { here = new Set((await store.state()).kept.keys()); } catch (_) { here = new Set(); } }
    async function offload(b) { try { await store.offload(b.id); } catch (e) { say(why(e)); } await look(); render(); }
    async function keep(b) { try { await store.remove(b.id); await fileOf(b.id); } catch (e) { say(why(e)); } render(); }
    // every book of the library stays here too, so it opens without the network; fetched quietly, one after the other
    async function keepAll() {
        if (keeping || storeBuild()) return;   // a phone keeps what was opened or asked for, not the whole shelf
        keeping = true;
        try { await keepBooks(store, cloud, books, () => { look().then(render); }); } catch (e) { console.warn('[Books]', e.message); }
        keeping = false; await look(); render();
    }

    const brief = briefingView({
        cloud, file: (id) => fileOf(id), say, why, redraw: () => render(),
        keep(card) {
            books = books.map((b) => (b.id === card.id ? card : b));
            learn().catch((e) => console.warn('[Books] topics:', e.message));
            for (const k of Object.values(known)) if (k.card.id === card.id) { k.card = card; k.etag = ''; }   // read again at the next look
            return remember();
        },
    });

    async function remember() { await chrome.storage.local.set({ [SK.bookCards]: known }); }
    // what was seen last stands at once and also without the network; only a library that is gone empties the shelf
    async function refresh() {
        try {
            const kept = (await chrome.storage.local.get({ [SK.bookCards]: {} }))[SK.bookCards] || {};
            known = kept; books = Object.values(kept).map((k) => k.card).sort((a, b) => b.added - a.added);
            if (books.length) { usable = true; await look(); render(); }
            usable = !!(await svc.openLibrary());
            if (!usable) { books = []; known = {}; render(); return; }
            ({ books, known } = await cloud.list(kept)); await remember(); await learn(); await look(); render();
            keepAll();
        } catch (e) { render(); console.warn('[Books]', e.message); }
    }
    async function addBook(file) {
        if (busy) return;
        busy = file.name; usable = true; render();
        say(T('Adding “{name}”…', { name: file.name }));
        try {
            const { card, already } = await cloud.add(file);
            if (!already) await store.put(card.id, new Blob([await file.arrayBuffer()], { type: 'application/epub+zip' })).catch((e) => console.warn('[Books] not kept:', e.message));
            say(already ? T('“{name}” is already in your books.', { name: card.title }) : T('“{name}” is in your Library.', { name: card.title }));
            busy = ''; await refresh();
        } catch (e) { say(why(e)); }
        busy = ''; render();
    }
    let opening = '';
    async function read(b) {
        if (opening) return;
        opening = b.id; render();
        try { await openBookReader(b, () => fileOf(b.id)); }
        catch (e) { say(why(e)); }
        opening = ''; render();
    }
    async function download(b) {
        try {
            const url = URL.createObjectURL(await fileOf(b.id));
            const a = el('a'); a.href = url; a.download = (b.title.replace(/[\\/:*?"<>|]+/g, ' ').trim() || 'book') + '.epub'; a.click();
            setTimeout(() => URL.revokeObjectURL(url), 60000);
        } catch (e) { say(why(e)); }
    }
    async function removeBook(b) {
        if (!(await confirmSheet({ title: T('Delete “{name}”?', { name: b.title }), text: T('The book is removed from your library on all your devices.') }))) return;
        try { await cloud.remove(b.id); await store.remove(b.id).catch(() => {}); open = ''; books = books.filter((x) => x.id !== b.id); await refresh(); }
        catch (e) { say(why(e)); }
    }

    // the shelf belongs to the list: away while an article, the graph or the analytics take its place
    if (list) new MutationObserver(() => { shelf.hidden = away(); }).observe(list, { attributes: true, attributeFilter: ['style'] });
    search?.addEventListener('input', () => { if (books.length) render(); });
    followPick((p) => { pick = p; if (books.length) render(); });
    // asked when the Library comes into view, at most once a minute
    let asked = 0;
    const history = document.getElementById('historyScreen');
    if (history && typeof IntersectionObserver === 'function') new IntersectionObserver((e) => { if (e.some((x) => x.isIntersecting) && Date.now() - asked > 60000) { asked = Date.now(); refresh(); } }).observe(history);

    function take(file) {
        const kind = fileKind(file);
        if (kind === 'book') { ui.showScreen('history'); addBook(file); }
        else if (kind === 'pdf' && attachPdf) { ui.showScreen('main'); attachPdf(file); }
        else say(T('Kaivou takes EPUB books and PDF files.'));
    }
    watchFileDrop(take);
    // a file dropped on the home page is handed to the window it opens. Made again here: what an object of the other window
    // reads is not an ArrayBuffer of this one, and the PDF reader tells them apart
    window.aishTakeFile = (f) => take(new File([f], f.name, { type: f.type }));

    return { refresh, addBook, take };
}
