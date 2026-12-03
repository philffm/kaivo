// modules/notesView.js — the Notes tab: your notes, your highlights, the AI's highlights and the comments on them, and the questions
// about saved articles that were saved to the notes, newest first.
//   List (grouped by day) or Grid (sticky notes); the grid is the default from 720px. The composer is docked at the bottom, in
//   thumb and mouse reach, and opens upwards.
// Highlights live in hl:all and are only read here. A comment on a highlight is its own record in the notes store (see notesStore.js),
// so nothing on this tab rewrites the highlight array that page scripts write.
import { T, TN, TU } from './feedI18n.js';
import { undoToast } from './confirmSheet.js';
import { SK, isNoteRecKey, isHlPageKey, articleRecKey } from './storageKeys.js';
import { renderAnswer } from './qaView.js';
import { cleanAnswer } from './conversation.js';
import { createHighlightStore } from './highlightStore.js';
import { iconEl } from './icons.js';
import { isMac } from './shortcuts.js';
import { createNotesStore } from './notesStore.js';
import { pageKeyForUrl, isBookPage, BOOK_HOST } from './pageKey.js';
import { splitTags } from './noteText.js';
import { syncTabbar } from './tabbar.js';

const store = createNotesStore();
const WIDE = 720;
export const FREE = '__free';   // the "no article" group in the By article pane
const BOOK = 'book:';           // the source id of a book on an e-reader: no article, no page to open
const getL = (keys) => new Promise((r) => chrome.storage.local.get(keys, r));
const $ = (id) => document.getElementById(id);

const state = { view: null, arrange: null, uiRef: null };   // the List/Grid and By date/By source choices are shared by every pane
const shared = { tag: '', article: '' };               // filters that every pane follows (a tag or an article picked in any pane)
const instances = new Set();                           // every mounted pane: the Notes screen itself, and Notes shown inside a split view
const lsGet = (k) => { try { return window.localStorage.getItem(k); } catch (_) { return null; } };
const lsSet = (k, v) => { try { window.localStorage.setItem(k, v); } catch (_) { /* private mode */ } };

// ── tiny DOM helpers ──
function el(tag, cls, text) { const e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; }
function button(label, cls, onClick) { const b = el('button', cls, label); b.type = 'button'; b.addEventListener('click', onClick); return b; }
const stripQuery = (u) => String(u || '').split('#')[0].split('?')[0];

export { splitTags };

/** The stream: notes and highlights together, newest first. Pure: everything it needs is passed in. */
export function buildStream({ notes, comments, highlights, articles, questions }) {
    const byKey = new Map();
    // the address without its query names a page only where the query does not (one video is not another)
    for (const a of articles || []) { if (!a || !a.url) continue; const s = { id: a.id, title: a.title || a.url, site: (() => { try { return new URL(a.url).host.replace(/^www\./, ''); } catch (_) { return ''; } })() }; const key = pageKeyForUrl(a.url); byKey.set(key, s); if (!key.includes('?')) byKey.set(stripQuery(a.url), s); }
    const source = (url) => { if (!url) return null; const key = pageKeyForUrl(url); return byKey.get(url) || byKey.get(key) || (key.includes('?') ? null : byKey.get(stripQuery(url))) || null; };
    const out = [];
    // a highlight from a book on an e-reader (koreader/…/books.lua) says which book: that is its source, there is no page
    const fromBook = (b) => (b && b.id && b.title ? { id: BOOK + b.id, title: b.title, site: b.authors || '', book: true } : null);
    const books = new Map();
    for (const h of highlights || []) { const s = h && !h.dismissed ? fromBook(h.book) : null; if (s) books.set(h.url, s); }
    // a note about a book carries its title, so it stays with the book also when none of its highlights is left
    const ofBook = (n) => (isBookPage(n.url) ? books.get(n.url) || fromBook({ id: n.url.slice(BOOK_HOST.length), title: n.title || n.url }) : null);
    for (const n of notes || []) out.push({ kind: 'note', id: n.id, text: n.text, tags: n.tags || [], when: n.created, url: n.url || '', quote: n.quote || '', source: ofBook(n) || source(n.url) });
    for (const h of highlights || []) {
        if (!h || !h.id || !h.text || h.dismissed) continue;
        const c = comments && comments[h.id];
        const typed = !!(c && c.readerText && String(c.readerText).trim() === String(c.text).trim());   // still the words typed on the e-reader
        out.push({ kind: h.type === 'ghost' ? 'ghost' : 'user', id: h.id, text: h.text, tags: (c && c.tags) || [], when: h.timestamp, url: h.url || '', comment: c ? c.text : '', source: fromBook(h.book) || source(h.url), ...(h.book ? { book: h.book } : {}), ...(h.chapter ? { chapter: h.chapter } : {}), ...(typed ? { fromReader: true } : {}) });
    }
    for (const t of questions || []) out.push({ kind: 'qa', id: t.id, articleId: t.articleId, text: t.q, answer: t.a, tags: [], when: t.ts, url: t.url || '', source: source(t.url) });
    return out.sort((a, b) => String(b.when).localeCompare(String(a.when)));
}

const isBook = (i) => !!(i.source && i.source.book);   // a marked passage of a book, or a note about one

export function filterStream(items, { filter = 'all', q = '', tag = '', article = '' } = {}) {
    const words = String(q).toLowerCase().split(/\s+/).filter(Boolean);
    return items.filter((i) => {
        if (filter === 'mine' && (i.kind !== 'user' || isBook(i))) return false;   // passages of books have a view of their own
        if (filter === 'books' && !isBook(i)) return false;
        if (filter === 'ai' && i.kind !== 'ghost') return false;
        if (filter === 'notes' && i.kind !== 'note') return false;
        if (filter === 'questions' && i.kind !== 'qa') return false;
        if (tag && !(i.tags || []).some((t) => t.toLowerCase() === tag.toLowerCase())) return false;
        if (article && (article === FREE ? !!i.source : !(i.source && i.source.id === article))) return false;
        if (!words.length) return true;
        const hay = [i.text, i.comment, i.answer, (i.tags || []).join(' '), i.source && i.source.title, i.source && i.source.site].filter(Boolean).join(' ').toLowerCase();
        return words.every((w) => hay.includes(w));
    });
}

const dayKey = (iso) => { const d = new Date(iso); return isNaN(d) ? '' : d.getFullYear() + '-' + (d.getMonth() + 1) + '-' + d.getDate(); };
function dayLabel(iso) {
    const d = new Date(iso); if (isNaN(d)) return '';
    const now = new Date(), y = new Date(now); y.setDate(now.getDate() - 1);
    if (dayKey(d) === dayKey(now)) return T('Today');
    if (dayKey(d) === dayKey(y)) return T('Yesterday');
    return d.toLocaleDateString(undefined, { weekday: 'long', month: 'short', day: 'numeric' });
}
const timeLabel = (iso) => { const d = new Date(iso); return isNaN(d) ? '' : (dayKey(d) === dayKey(new Date()) ? d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }) : d.toLocaleDateString(undefined, { month: 'short', day: 'numeric' })); };

const KIND = () => ({ user: { icon: 'pencil', label: T('Highlight') }, ghost: { icon: 'sparkles', label: T('AI highlight') }, note: { icon: 'sticky-note', label: T('Your note') }, qa: { icon: 'message-square', label: T('Question') } });
/** What an entry is called: it says where it is from, a book or your own words. */
function kindOf(item) {
    if (item.kind === 'user' && isBook(item)) return { icon: 'book-open', label: T('From the book') };
    if (item.kind === 'note' && isBook(item)) return { icon: 'sticky-note', label: T('Your note on the book') };
    return KIND()[item.kind];
}

// ── one sticky ──
function sticky(item, inst, { grouped = false } = {}) {
    const k = kindOf(item);
    const card = el('article', 'st st-' + item.kind);
    const head = el('header'); const kind = el('span', 'st-kind'); kind.append(iconEl(k.icon), document.createTextNode(' ' + k.label));
    head.append(kind, el('span', 'st-when', [grouped ? item.chapter : '', timeLabel(item.when)].filter(Boolean).join(' · ')));
    card.append(head);
    card.append(el('p', item.kind === 'note' ? 'st-note-text' : item.kind === 'qa' ? 'st-ask' : 'st-q', item.text));
    if (item.kind === 'qa') { const answer = el('div', 'st-answer'); renderAnswer(answer, cleanAnswer(item.answer)); card.append(answer); }
    if (item.kind === 'note' && item.quote) card.append(el('p', 'st-quote', '“' + item.quote + '”'));
    const editing = inst.editing === item.id;
    if (item.comment && !editing) {
        const c = el('p', 'st-c' + (item.fromReader ? ' st-reader' : ''));
        if (item.fromReader) c.append(el('strong', 'st-from', T('Your note from the reader')));
        c.append(iconEl('message-square'), document.createTextNode(' ' + item.comment)); card.append(c);
    }
    if (editing) card.append(editor(item, inst));
    const foot = el('footer');
    if (grouped) { /* the group names the source */ }
    else if (item.source && item.source.book && !inst.article) {   // a tap shows this book only; what is written then is a note about it
        const on = shared.article === item.source.id;
        const b = button('', 'st-src st-book', () => { shared.article = on ? '' : item.source.id; renderAll(); });
        b.append(iconEl('book-open'), document.createTextNode(' ' + item.source.title)); b.setAttribute('aria-pressed', String(on)); if (item.source.site) b.title = item.source.site; foot.append(b);
    }
    else if (item.source && !inst.article) { const a = button(item.source.title, 'st-src', () => { if (item.url && chrome.tabs && chrome.tabs.create) chrome.tabs.create({ url: item.url }); }); a.title = T('Open the page'); foot.append(a); }
    for (const t of item.tags || []) foot.append(button('#' + t, 'st-tag', () => { shared.tag = shared.tag === t ? '' : t; renderAll(); }));
    const actions = el('span', 'st-actions');
    if (!editing) {
        if (item.kind === 'qa') {
            // the question stays with its article; it only leaves the notes
            actions.append(button(T('Remove from notes'), 'st-act st-del', () => removeWithUndo(item, T('Removed from notes'), () => leaveNotes(item))));
        } else if (item.kind === 'note') {
            actions.append(button(T('Edit'), 'st-act', () => { inst.editing = item.id; render(inst); }));
            actions.append(button(T('Delete'), 'st-act st-del', () => removeWithUndo(item, T('Note deleted'), () => store.remove(item.id))));
        } else {
            actions.append(button(item.comment ? T('Edit comment') : T('Comment'), 'st-act', () => { inst.editing = item.id; render(inst); }));
            actions.append(button(T('Remove'), 'st-act st-del', () => removeWithUndo(item, T('Highlight removed'), () => removeHighlight(item))));
        }
    }
    foot.append(actions);
    card.append(foot);
    return card;
}

/**
 * Removes a highlight the way the page itself does: your own is taken out of the list and gets a deletion marker for sync; an AI highlight is kept
 * as dismissed (so it never comes back) and needs no marker. Its comment goes with it. Pages that show it follow the storage change on their own.
 */
// Delete without asking first: the card disappears at once, the delete runs when the Undo toast runs out.
const hiddenItems = new Set();
function removeWithUndo(item, message, commit) {
    hiddenItems.add(item.id); renderAll();
    undoToast(message, {
        commit: async () => { await commit(); hiddenItems.delete(item.id); },
        undo: () => { hiddenItems.delete(item.id); renderAll(); },
    });
}

async function leaveNotes(item) {
    const { default: StorageManager } = await import('./storageManager.js');
    const turns = await StorageManager.getConversation(item.articleId);
    const turn = turns.find((t) => t.id === item.id);
    if (!turn) return false;
    delete turn.noted;
    return StorageManager.saveConversation(item.articleId, turns);
}

async function removeHighlight(item) {
    if (!item.url || !item.id) return false;
    const ghost = item.kind === 'ghost';
    await createHighlightStore({ storage: chrome.storage.local }).apply([{ op: ghost ? 'dismiss' : 'remove', page: item.url, id: item.id }]);
    if (!ghost) { try { const r = chrome.runtime.sendMessage({ action: 'syncHlDeleted', ids: [item.id] }); if (r && r.catch) r.catch(() => {}); } catch (_) { /* the worker restarts on the next event */ } }
    await store.setComment(item.id, { text: '', tags: [] });
    return true;
}

function editor(item, inst) {
    const box = el('div', 'st-edit');
    const draft = item.kind === 'note' && (item.tags || []).some((t) => String(t).toLowerCase() === 'draft');   // written as Markdown: a last line "#word" is text
    const ta = document.createElement('textarea'); ta.rows = 3; ta.className = 'st-ta'; ta.value = item.kind === 'note' ? item.text : (item.comment || '');
    ta.placeholder = item.kind === 'note' ? T('Write a note…') : T('Add a comment…'); ta.setAttribute('aria-label', ta.placeholder);
    const row = el('div', 'st-edit-row');
    const save = button(T('Save'), 'button-primary btn-sm', async () => {
        const { text, tags } = draft ? { text: ta.value.trim(), tags: [] } : splitTags(ta.value);
        if (item.kind === 'note') await store.update(item.id, { text: text || item.text, tags: tags.length ? tags : item.tags });
        else await store.setComment(item.id, { text, tags: tags.length ? tags : item.tags, url: item.url });
        inst.editing = ''; renderAll();
    });
    const cancel = button(T('Cancel'), 'button-secondary btn-sm', () => { inst.editing = ''; render(inst); });
    if (item.kind !== 'note' && item.comment) row.append(button(T('Remove comment'), 'button-danger-outline btn-sm', async () => { await store.setComment(item.id, { text: '', tags: [] }); inst.editing = ''; renderAll(); }));
    row.append(cancel, save);
    ta.addEventListener('keydown', (e) => { if (e.key === 'Escape') { inst.editing = ''; render(inst); } else if ((e.metaKey || e.ctrlKey) && e.key === 'Enter') save.click(); });
    box.append(ta, row);
    const grow = () => { ta.style.height = 'auto'; ta.style.height = Math.min(window.innerHeight * 0.6, ta.scrollHeight + 2) + 'px'; };
    ta.addEventListener('input', grow);
    setTimeout(() => { grow(); ta.focus(); }, 0);
    return box;
}

// ── the panes ──
function viewMode() { return state.view || lsGet('aish.notesView') || ((window.innerWidth || 0) >= WIDE ? 'grid' : 'list'); }
function arrangement() { return (state.arrange || lsGet('aish.notesArrange')) === 'source' ? 'source' : 'date'; }

/**
 * The questions saved to the notes. Only articles that were asked something are read (qaCount), a few at a time: their records
 * hold the full text. `only`: one article's id.
 */
export async function savedQuestions(articles, read = getL, only = '') {
    const asked = (articles || []).filter((a) => a && a.id && a.qaCount > 0 && (!only || a.id === only)), out = [];
    for (let i = 0; i < asked.length; i += 20) {
        const part = asked.slice(i, i + 20), got = await read(part.map((a) => articleRecKey(a.id)));
        for (const a of part) {
            const turns = (got[articleRecKey(a.id)] || {}).conversation;
            for (const t of Array.isArray(turns) ? turns : []) {
                if (t && t.noted && t.id && t.q) out.push({ id: t.id, q: t.q, a: t.a || '', ts: t.ts || '', url: a.url || '', articleId: a.id });
            }
        }
    }
    return out;
}

/** questions: false leaves them out (counting them would read article records); an article id reads only that article's. */
async function load({ questions = true } = {}) {
    const [d, highlights, { notes, comments }] = await Promise.all([getL({ [SK.articlesIndex]: [] }), createHighlightStore({ storage: chrome.storage.local }).all({ dismissed: true }), store.list()]);
    const articles = Array.isArray(d[SK.articlesIndex]) ? d[SK.articlesIndex] : [];
    return { notes, comments, highlights, articles, questions: questions ? await savedQuestions(articles, getL, typeof questions === 'string' ? questions : '') : [] };
}

/**
 * The same items by what they belong to, for "By source": a book, an article, a page that is not saved, or nothing. The source
 * with the newest item comes first and what belongs to nothing comes last. A book reads front to back: the notes about it,
 * then its passages, oldest first. Everything else stays newest first, as it came.
 */
export function groupBySource(list) {
    const groups = new Map();
    for (const i of list) {
        const page = !i.source && i.url ? pageKeyForUrl(i.url) : '';
        const key = i.source ? i.source.id : page ? 'page:' + page : FREE;
        let g = groups.get(key);
        if (!g) groups.set(key, g = { key, source: i.source || null, url: i.url || '', items: [], newest: '' });
        g.items.push(i);
        if (String(i.when) > g.newest) g.newest = String(i.when);
    }
    const rank = (i) => (i.kind === 'note' ? 0 : 1), when = (a, b) => String(a.when).localeCompare(String(b.when));
    for (const g of groups.values()) {
        if (g.source && g.source.book) g.items.sort((a, b) => rank(a) - rank(b) || (rank(a) ? when(a, b) : when(b, a)));
    }
    return [...groups.values()].sort((a, b) => (a.key === FREE) - (b.key === FREE) || b.newest.localeCompare(a.newest));
}

const SHOWN = 50;   // of a source's page, until "Show more"

/** What "By source" calls a source, and the line under the name. */
function sourceWords(g) {
    let page = '';
    try { const u = new URL(g.url); page = u.host.replace(/^www\./, '') + (u.pathname === '/' ? '' : u.pathname); } catch (_) { page = g.url; }
    const book = !!(g.source && g.source.book);
    return { book, title: g.key === FREE ? T('Without a source') : g.source ? g.source.title : page,
        sub: g.source ? [g.source.site, book ? T('Book') : T('Article')].filter(Boolean).join(' · ') : '',
        icon: book ? 'book-open' : g.key === FREE ? 'sticky-note' : 'file-text' };
}
/** The source whose page is open in this pane ('' = the list). A book picked in the date view counts too. */
const openSource = (inst) => inst.source || shared.article;
function leaveSource(inst) {
    const was = openSource(inst);
    inst.source = ''; inst.whole.clear();
    if (shared.article) { shared.article = ''; renderAll(); }
    render(inst, was);
}

/** "By source": the sources as a list; a press goes into that source. */
function sourceList(list, inst) {
    return groupBySource(list).map((g) => {
        const w = sourceWords(g);
        const head = button('', 'notes-src-head', () => { inst.source = g.key; render(inst, '', true); });
        head.dataset.source = g.key;
        const words = el('span', 'notes-src-title'); words.append(el('strong', null, w.title)); if (w.sub) words.append(el('span', 'notes-src-sub', w.sub));
        head.append(iconEl(w.icon), words, el('span', 'notes-src-n', String(g.items.length)), iconEl('chevron-right'));
        const section = el('section', 'notes-src'); section.append(head);
        return section;
    });
}

/** One source's page: back to the list, its name, what can be done with it, its entries one by one. */
function sourcePage(g, inst, grid) {
    const w = sourceWords(g), section = el('section', 'notes-src notes-src-page');
    const back = button('', 'notes-src-back', () => leaveSource(inst)); back.append(iconEl('arrow-left'), document.createTextNode(' ' + T('All sources')));
    section.append(back, el('h3', 'notes-src-name', w.title));
    if (w.sub) section.append(el('p', 'notes-src-sub', w.sub));
    const actions = el('div', 'notes-src-actions');
    if (w.book && inst.composer) {
        actions.append(button(T('Add a note on this book'), 'mcp-link-button', () => {
            const plus = $('notesPlus');   // on the iPhone the field waits behind it
            if (plus) plus.click(); else inst.composer.querySelector('textarea').focus();
        }));
    } else if (g.source && !w.book && g.url) actions.append(button(T('Open the page'), 'mcp-link-button', () => { if (chrome.tabs && chrome.tabs.create) chrome.tabs.create({ url: g.url }); }));
    if (actions.childElementCount) section.append(actions);
    const whole = !!(inst.q || shared.tag) || inst.whole.has(g.key), part = whole ? g.items : g.items.slice(0, SHOWN);
    const cards = el('div', grid ? 'notes-grid' : 'notes-src-list'); for (const i of part) cards.append(sticky(i, inst, { grouped: true })); section.append(cards);
    if (part.length < g.items.length) section.append(button(T('Show {n} more', { n: g.items.length - part.length }), 'mcp-link-button', () => { inst.whole.add(g.key); render(inst); }));
    return section;
}

/** Which articles carry items, and how many of each kind: the By article pane. */
export function groupByArticle(all) {
    const g = new Map();
    for (const i of all) {
        const key = i.source ? i.source.id : FREE;
        const row = g.get(key) || { key, title: i.source ? i.source.title : '', site: i.source ? i.source.site : '', n: 0, mine: 0, ai: 0, notes: 0, newest: '' };
        row.n++; row[i.kind === 'user' ? 'mine' : i.kind === 'ghost' ? 'ai' : 'notes']++;
        if (String(i.when) > row.newest) row.newest = String(i.when);
        g.set(key, row);
    }
    return [...g.values()].sort((a, b) => String(b.newest).localeCompare(String(a.newest)));
}
export function tagCounts(all) {
    const counts = {}; for (const i of all) for (const t of i.tags || []) counts[t] = (counts[t] || 0) + 1;
    return Object.keys(counts).sort((a, b) => counts[b] - counts[a] || a.localeCompare(b)).map((t) => ({ tag: t, n: counts[t] }));
}

/** `focus`: the source to put the keyboard on in the list; `entered`: a source was just opened (its way back gets it). */
async function render(inst, focus = '', entered = false) {
    if (!inst || !inst.body) return;
    const token = ++inst.token;
    const data = await load({ questions: inst.mode === 'article' ? inst.article.id : true });
    if (token !== inst.token) return;
    const stream = buildStream(data), all = stream.filter((i) => !hiddenItems.has(i.id));
    if (inst.mode === 'article') return renderOfArticle(inst, all);
    if (inst.mode === 'articles') return renderArticles(inst, all);
    if (inst.mode === 'tags') return renderTags(inst, all);
    if (inst.booksTab) {   // "Books" only where there are any; a removal that can still be undone does not take it away
        const some = stream.some(isBook);
        inst.booksTab.hidden = inst.booksTab.disabled = !some;   // disabled as well: the arrow keys of the bar pass over it
        inst.show(!some && inst.filter === 'books' ? 'all' : inst.filter);
    }
    const bySource = inst.mode === 'stream' && arrangement() === 'source';
    const about = bySource ? openSource(inst) : shared.article;   // on a book's page, what is written below is about that book
    if (inst.composer) { const of = about.startsWith(BOOK) ? all.find((i) => i.source && i.source.id === about) : null; inst.composer.setBook(of ? { url: of.url, title: of.source.title } : null); }
    const narrow = { filter: inst.filter, tag: shared.tag, article: bySource ? '' : shared.article };
    let list = filterStream(all, { ...narrow, q: inst.q });
    if (inst.live && inst.composer) {   // while one writes, the list never empties: without a match it stays whole and the field says so
        const searching = !!inst.q.trim(), found = list.length;
        if (searching && !found) list = filterStream(all, narrow);
        inst.composer.say(!searching ? '' : found ? T('{n} matching · ⌘/Ctrl+Enter saves a new note', { n: found }) : T('Nothing on this yet · ⌘/Ctrl+Enter saves it'));
    }
    const mode = viewMode();
    const frag = document.createDocumentFragment();

    // a source's page, as long as the source is there; filters and search narrow what it shows
    const inside = bySource && about ? groupBySource(all).find((g) => g.key === about) : null;
    if (bySource && about && !inside) inst.source = '';
    const top = tagCounts(all).slice(0, 8);
    if (top.length) { const row = el('div', 'notes-tags'); for (const t of top) { const b = button('#' + t.tag, 'mcp-chip' + (shared.tag === t.tag ? ' is-selected' : ''), () => { shared.tag = shared.tag === t.tag ? '' : t.tag; renderAll(); }); b.setAttribute('aria-pressed', String(shared.tag === t.tag)); row.append(b); } frag.append(row); }
    if (shared.article && !bySource) { const a = all.find((i) => (i.source ? i.source.id : FREE) === shared.article); const row = el('div', 'notes-tags'); const b = button('✕ ' + (shared.article === FREE ? T('Notes without an article') : (a && a.source ? a.source.title : T('Article'))), 'mcp-chip is-selected', () => { shared.article = ''; renderAll(); }); row.append(b); frag.append(row); }

    if (!all.length) {
        const empty = el('div', 'notes-empty'); empty.append(el('p', null, T('No notes yet.')), el('p', 'mcp-row-hint', T('Write one below, or highlight text on any page. Your highlights and the AI’s show up here too.')));
        frag.append(empty);
    } else if (inside) {
        const shown = groupBySource(list).find((g) => g.key === inside.key) || { ...inside, items: [] };
        frag.append(sourcePage(shown, inst, mode === 'grid'));
        if (!shown.items.length) frag.append(el('div', 'notes-empty', T('Nothing matches.')));
    } else if (!list.length) frag.append(el('div', 'notes-empty', T('Nothing matches.')));
    else if (bySource) frag.append(...sourceList(list, inst));
    else if (mode === 'grid') {
        const grid = el('div', 'notes-grid'); for (const i of list) grid.append(sticky(i, inst)); frag.append(grid);
    } else {
        let last = '';
        for (const i of list) {
            const day = dayKey(i.when);
            if (day !== last) { last = day; frag.append(el('p', 'settings-caption', TU(dayLabel(i.when)))); }
            frag.append(sticky(i, inst));
        }
    }
    inst.body.replaceChildren(frag);
    if (entered) { const back = inst.body.querySelector('.notes-src-back'); if (back) { back.focus({ preventScroll: true }); if (typeof back.scrollIntoView === 'function') back.scrollIntoView({ block: 'nearest' }); } }
    if (focus) { const head = [...inst.body.querySelectorAll('.notes-src-head')].find((b) => b.dataset.source === focus); if (head) { head.focus({ preventScroll: true }); if (typeof head.scrollIntoView === 'function') head.scrollIntoView({ block: 'nearest' }); } }
    const mark = (group, key, on) => { if (group) group.querySelectorAll('button').forEach((b) => { const is = b.dataset[key] === on; b.setAttribute('aria-checked', String(is)); b.classList.toggle('on', is); }); };
    mark(inst.toggle, 'view', mode); mark(inst.arrange, 'arrange', arrangement());
    if (inst.count) inst.count.hidden = !!inside;
    if (inst.count) inst.count.textContent = list.length === all.length ? TN(all.length, '{n} item', '{n} items') : T('{a} of {b}', { a: list.length, b: all.length });
}

function renderArticles(inst, all) {
    const rows = groupByArticle(all), frag = document.createDocumentFragment();
    if (!rows.length) frag.append(el('div', 'notes-empty', T('Nothing here yet.')));
    for (const r of rows) {
        const wrap = el('div', 'notes-row-wrap');
        const b = button('', 'notes-row' + (shared.article === r.key ? ' is-selected' : ''), () => { shared.article = shared.article === r.key ? '' : r.key; renderAll(); });
        b.setAttribute('aria-pressed', String(shared.article === r.key));
        b.append(el('span', 'notes-row-title', r.key === FREE ? T('Notes without an article') : r.title), el('span', 'mcp-row-hint', [r.site, [r.mine && '✏️ ' + r.mine, r.ai && '✨ ' + r.ai, r.notes && '📝 ' + r.notes].filter(Boolean).join('  ')].filter(Boolean).join(' · ')));
        wrap.append(b);
        if (r.key !== FREE && !r.key.startsWith(BOOK)) wrap.append(button(T('Open'), 'notes-open', () => openArticle(r.key)));   // the article itself, in History
        frag.append(wrap);
    }
    inst.body.replaceChildren(frag);
}

/** Shows one article in History (the lean index entry is enough: the detail view loads the rest). */
async function openArticle(id) {
    const index = (await getL({ [SK.articlesIndex]: [] }))[SK.articlesIndex];
    const article = Array.isArray(index) ? index.find((a) => a && a.id === id) : null;
    if (!article) return;
    const mod = await import('./articleManager.js');
    mod.openArticleInHistory(article);
}

/** What one article carries, for its detail view: its notes, your highlights and the AI's, with their comments. */
function renderOfArticle(inst, all) {
    const mine = all.filter((i) => i.source && i.source.id === inst.article.id);
    const frag = document.createDocumentFragment();
    if (!mine.length) frag.append(el('p', 'mcp-row-hint', T('No notes on this article yet.')));
    for (const i of mine) frag.append(sticky(i, inst));
    inst.body.replaceChildren(frag);
    if (inst.title) inst.title.textContent = T('Notes and highlights') + (mine.length ? ' · ' + mine.length : '');
    if (inst.onCount) inst.onCount(mine.length);
}

/** The small field under an article's notes: a note about this article, linked to its page. */
function articleComposer(inst) {
    const box = el('div', 'notes-article-add');
    const ta = document.createElement('textarea'); ta.rows = 2; ta.className = 'st-ta'; ta.placeholder = T('Write a note about this article…'); ta.setAttribute('aria-label', ta.placeholder);
    const row = el('div', 'st-edit-row');
    const add = button(T('Add note'), 'button-primary btn-sm', async () => {
        const { text, tags } = splitTags(ta.value); if (!text) { ta.focus(); return; }
        add.disabled = true;
        try { await store.add({ text, tags, url: inst.article.url, title: inst.article.title }); ta.value = ''; renderAll(); } finally { add.disabled = false; }
    });
    ta.addEventListener('keydown', (e) => { if ((e.metaKey || e.ctrlKey) && e.key === 'Enter') { e.preventDefault(); add.click(); } });
    row.append(el('span', 'notes-hint', T('End with #tags · ⌘/Ctrl+Enter to add')), add);
    box.append(ta, row);
    return box;
}

/** Notes for the History cards: { articleId → { mine, ai, notes } } for every article that has any. */
export async function noteCountsByArticle() {
    const out = new Map();
    for (const r of groupByArticle(buildStream(await load({ questions: false })))) if (r.key !== FREE) out.set(r.key, { mine: r.mine, ai: r.ai, notes: r.notes });
    return out;
}

let articlePane = null;
/** Mounts the notes of one article in `host` (its detail view); the previous article's pane is dropped. */
export function mountArticleNotes(host, article, { onCount = null } = {}) {
    if (articlePane) destroyNotesPane(articlePane);
    articlePane = createNotesPane(host, { mode: 'article', article: { id: article.id, url: article.url || '', title: article.title || '' }, composer: false, onCount });
    return articlePane;
}

function renderTags(inst, all) {
    const rows = tagCounts(all), frag = document.createDocumentFragment();
    if (!rows.length) frag.append(el('div', 'notes-empty', T('No tags yet. End a note with #tag.')));
    const cloud = el('div', 'notes-tags notes-cloud');
    for (const r of rows) { const b = button('#' + r.tag, 'mcp-chip' + (shared.tag === r.tag ? ' is-selected' : ''), () => { shared.tag = shared.tag === r.tag ? '' : r.tag; renderAll(); }); b.append(el('small', null, ' ' + r.n)); b.setAttribute('aria-pressed', String(shared.tag === r.tag)); cloud.append(b); }
    frag.append(cloud);
    inst.body.replaceChildren(frag);
}

function renderAll() { for (const i of instances) render(i); }

/** Builds one pane in `root`. mode: 'stream' (the notes, with search and filters), 'articles' or 'tags'. `primary` panes carry the ids and the composer. */
export function createNotesPane(root, { mode = 'stream', primary = false, composer: withComposer = primary, article = null, onCount = null } = {}) {
    const inst = { root, mode, primary, article, onCount, filter: 'all', q: '', editing: '', token: 0, body: null, toggle: null, arrange: null, count: null, title: null, source: '', whole: new Set() };
    const id = (name) => (primary ? name : '');
    const withId = (e, name) => { if (primary && name) e.id = name; return e; };
    const head = el('div', 'notes-head');
    if (mode === 'article') { inst.title = el('h4', 'notes-article-title', T('Notes and highlights')); head.append(inst.title); }
    else head.append(el('h2', null, mode === 'articles' ? T('By article') : mode === 'tags' ? T('Tags') : T('Notes')));
    const parts = [head];
    if (mode === 'stream') {
        const arrange = withId(el('div', 'a11y-seg notes-arrange'), id('notesArrange')); arrange.setAttribute('role', 'radiogroup'); arrange.setAttribute('aria-label', T('Arrange'));
        for (const [v, label] of [['date', T('By date')], ['source', T('By source')]]) {
            const b = button(label, '', () => { state.arrange = v; lsSet('aish.notesArrange', v); for (const i of instances) i.source = ''; renderAll(); }); b.dataset.arrange = v; b.setAttribute('role', 'radio'); arrange.append(b);
        }
        head.append(arrange); inst.arrange = arrange;
        const toggle = withId(el('div', 'a11y-seg notes-toggle'), id('notesViewToggle')); toggle.setAttribute('role', 'radiogroup'); toggle.setAttribute('aria-label', T('View'));
        for (const [v, sign, label] of [['list', '☰', T('List')], ['grid', '▦', T('Grid')]]) {
            const b = button(sign, '', () => { state.view = v; lsSet('aish.notesView', v); renderAll(); }); b.dataset.view = v; b.setAttribute('role', 'radio'); b.setAttribute('aria-label', label); b.title = label; toggle.append(b);
        }
        head.append(toggle); inst.toggle = toggle;
        const bar = el('div', 'notes-bar');
        const search = withId(document.createElement('input'), id('notesSearch')); search.type = 'search'; search.className = 'notes-search'; search.placeholder = T('Search highlights, comments, notes…'); search.autocomplete = 'off'; search.setAttribute('aria-label', T('Search'));
        let t = 0; search.addEventListener('input', () => { clearTimeout(t); t = setTimeout(() => { inst.q = search.value; render(inst); }, 120); });
        bar.append(search);
        // where a field for writing stands below, it searches too (the iPhone keeps its search button)
        inst.live = withComposer && !document.documentElement.dataset.compact;
        bar.hidden = inst.live;
        // the tab bar of History and Feeds
        const filters = el('div', 'tabbar notes-filters'); filters.dataset.tabbar = primary ? 'notes' : 'notes-pane'; filters.setAttribute('aria-label', T('Show'));
        const tabs = new Map();
        inst.show = (fid) => { inst.filter = fid; for (const [of, x] of tabs) x.classList.toggle('on', of === fid); syncTabbar(filters); };
        for (const [fid, label] of [['all', T('Everything')], ['mine', T('Mine')], ['ai', T('AI')], ['notes', T('Notes')], ['questions', T('Questions')], ['books', T('Books')]]) {
            const b = button(label, 'tabbar-btn' + (fid === 'all' ? ' on' : ''), () => { inst.show(fid); render(inst); });
            tabs.set(fid, b); filters.append(b);
        }
        inst.booksTab = tabs.get('books'); inst.booksTab.hidden = inst.booksTab.disabled = true;
        syncTabbar(filters);
        const count = withId(el('p', 'mcp-row-hint notes-count'), id('notesCount')); inst.count = count;
        parts.push(bar, filters, count);
    }
    inst.body = withId(el('div', 'notes-body'), id('notesBody'));
    parts.push(inst.body);
    if (withComposer) {
        let t = 0;
        const typed = inst.live ? (words, now) => { clearTimeout(t); const run = () => { if (inst.q === words) return; inst.q = words; render(inst); }; if (now) run(); else t = setTimeout(run, 120); } : null;
        inst.composer = composerEl(primary, typed); parts.push(inst.composer);
    }
    if (mode === 'article') parts.push(articleComposer(inst));
    root.replaceChildren(...parts);
    instances.add(inst);
    render(inst);
    return inst;
}

/** Removes a pane (a split view that no longer shows it). */
export function destroyNotesPane(inst) { if (!inst) return; instances.delete(inst); if (inst.root) inst.root.replaceChildren(); }

/** The docked composer: the Summarize screen's own pill (field + primary button) above the nav, in thumb and mouse reach. */
/** `typed(words, now)`: the field searches while one writes (null: it only writes). */
function composerEl(primary, typed = null) {
    const dock = el('div', 'controls-bar notes-dock notes-composer'); if (primary) dock.id = 'notesComposer';
    const card = el('div', 'input-card');
    const label = el('label', 'input-card-label', T('New note'));
    const hintRow = el('div', 'chip-row'); const hint = el('span', 'notes-hint', T('End with #tags · ⌘/Ctrl+Enter to add')); hintRow.append(hint);
    if (typed) hint.setAttribute('role', 'status');
    const fieldName = typed ? T('Search or write a note…') : T('New note');
    const target = el('span', 'notes-target'); target.hidden = true; hintRow.prepend(target);   // the book the note will be about
    let about = null;
    const pill = el('div', 'composer-pill');
    const ta = document.createElement('textarea'); ta.rows = 1; ta.className = 'input-card-textarea'; ta.placeholder = typed ? fieldName : T('Write a note, or a thought worth keeping…'); ta.setAttribute('aria-label', fieldName);
    if (primary) { ta.id = 'notesInput'; label.htmlFor = 'notesInput'; }
    const add = button('', 'button-primary notes-add', async () => { await submit(); });
    add.append(iconEl('plus'), document.createTextNode(' '), el('span', null, T('Add')));
    // The same keycap as Summarize's button (drawn by CSS from data-kbd); the textarea already submits on Cmd/Ctrl+Enter
    { const mac = isMac(); add.dataset.kbd = (mac ? '⌘' : 'Ctrl') + ' ↵'; add.setAttribute('aria-keyshortcuts', mac ? 'Meta+Enter' : 'Control+Enter'); }
    const grow = () => { ta.style.height = 'auto'; ta.style.height = Math.min(96, ta.scrollHeight) + 'px'; };
    async function submit() {
        const { text, tags } = splitTags(ta.value); if (!text) { ta.focus(); return; }
        add.disabled = true;
        try { await store.add({ text, tags, ...(about || {}) }); ta.value = ''; grow(); if (typed) typed('', true); renderAll(); } finally { add.disabled = false; }
    }
    // one line is searched for (without its #tags); from the second line on it is writing, and the list stays whole
    const wanted = () => (ta.value.includes('\n') ? '' : splitTags(ta.value).text);
    ta.addEventListener('input', () => { grow(); if (typed) typed(wanted()); });
    ta.addEventListener('keydown', (e) => { if ((e.metaKey || e.ctrlKey) && e.key === 'Enter') { e.preventDefault(); submit(); } else if (e.key === 'Escape') { ta.value = ''; grow(); if (typed) typed('', true); ta.blur(); } });
    dock.say = (text) => { const next = text || T('End with #tags · ⌘/Ctrl+Enter to add'); if (hint.textContent !== next) hint.textContent = next; };
    pill.append(ta, add);
    card.append(label, hintRow, pill);
    dock.append(card);
    dock.setBook = (book) => {
        about = book; target.hidden = !book;
        target.replaceChildren(...(book ? [iconEl('book-open'), document.createTextNode(' ' + book.title)] : []));
        ta.setAttribute('aria-label', book ? fieldName + ': ' + book.title : fieldName);
    };
    return dock;
}

// ── wiring ──
let screenPane = null;
function build() { const root = $('notesRoot'); if (root && !screenPane) screenPane = createNotesPane(root, { mode: 'stream', primary: true }); }
export function onNotesScreenShown() { build(); renderAll(); }

// Split view: a pane choice in History or Feeds ("Notes"), and the Notes screen's own panes ("By article", "Tags").
const PANES = { history: { notes: 'historyNotesPane' }, feeds: { notes: 'feedsNotesPane' }, notes: { articles: 'notesArticlesPane', tags: 'notesTagsPane' } };
const mounted = new Map();
function onWorkspaceView(e) {
    const { scope, view, open } = e.detail || {};
    const id = PANES[scope] && PANES[scope][view]; if (!id) return;
    const root = $(id); if (!root) return;
    if (open && !mounted.has(id)) mounted.set(id, createNotesPane(root, { mode: view === 'notes' ? 'stream' : view, primary: false, composer: view === 'notes' }));
    if (!open && mounted.has(id)) { destroyNotesPane(mounted.get(id)); mounted.delete(id); }
}

export function initNotesView(ui) {
    state.uiRef = ui || null;
    build();
    document.addEventListener('aish:ws-view', onWorkspaceView);
    let timer = 0;
    chrome.storage.onChanged.addListener((changes, area) => {
        if (area !== 'local') return;
        if (!(SK.annotations in changes || SK.hlIndex in changes || SK.notesIndex in changes || Object.keys(changes).some((k) => isNoteRecKey(k) || isHlPageKey(k)) || SK.articlesIndex in changes)) return;
        if ([...instances].some((i) => i.editing)) return;   // not while someone is typing in a note
        const visible = document.body.dataset.screen === 'notes' || [...mounted.values()].length || (articlePane && articlePane.root && articlePane.root.isConnected);
        if (!visible) return;
        clearTimeout(timer); timer = setTimeout(renderAll, 150);
    });
    window.addEventListener('resize', () => { if (!state.view && !lsGet('aish.notesView') && document.body.dataset.screen === 'notes') renderAll(); }, { passive: true });
}
