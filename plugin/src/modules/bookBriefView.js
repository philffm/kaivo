// modules/bookBriefView.js — the briefing under a book on the shelf (bookBrief.js makes it). Only asked for by a button,
// which says who gets the title and author. What the model says is shown as plain text.
import { T, uiLocale } from './feedI18n.js';
import { topicLabel } from './topicConcepts.js';
import { aiAddress, outsideHost, recipient } from './aiConsent.js';
import { aiComplete, languageName } from './feedAi.js';
import { readChapters } from './epubBook.js';
import { languageRule } from './languages.js';
import { makeBriefing, quoteHighlight } from './bookBrief.js';
import { createHighlightStore } from './highlightStore.js';
import { BOOK_HOST } from './pageKey.js';

const el = (tag, cls, text) => { const n = document.createElement(tag); if (cls) n.className = cls; if (text) n.textContent = text; return n; };
const button = (label, cls, on) => { const b = el('button', cls, label); b.type = 'button'; b.addEventListener('click', on); return b; };

const ownLanguageRule = async () => languageRule((await chrome.storage.sync.get('selectedLanguage')).selectedLanguage);

async function receiver() {
    const address = await aiAddress();
    const outside = outsideHost(address);
    if (outside) return recipient(outside);
    try { return new URL(address).hostname; } catch (_) { return ''; }
}

/** cloud: bookCloud; file(id): the book's EPUB; keep(card): the shelf takes the new card; redraw(): the shelf draws again. */
export function briefingView({ cloud, file, say, why, keep, redraw }) {
    const store = createHighlightStore({ storage: chrome.storage.local });
    const busy = new Map(), saved = new Map();   // book id → the step shown; book id → ids of saved quotes
    let who = null;

    async function ask(book) {
        if (busy.has(book.id)) return;
        const step = (text) => { busy.set(book.id, text); redraw(); };
        step(T('Asking about the book…'));
        try {
            const briefing = await makeBriefing({
                card: book, language: await languageName(), rule: await ownLanguageRule(), by: who || '',
                ask: (system, user) => aiComplete(system, user),
                chapters: async () => { step(T('Checking the quotes in your copy…')); return readChapters(await file(book.id)); },
            });
            await keep(await cloud.setBriefing(book.id, briefing));
        } catch (e) { if (!e.cancelled) say(why(e)); }
        busy.delete(book.id); redraw();
    }

    async function save(book, quote) {
        try {
            const hl = quoteHighlight(book, quote);
            await store.apply([{ op: 'add', hl }]);
            saved.get(book.id).add(hl.id); redraw();
        } catch (e) { say(why(e)); }
    }

    function quoteRow(book, q) {
        const row = el('li', 'book-quote');
        row.append(el('blockquote', '', q.text));
        const foot = el('div', 'book-quote-foot');
        const where = q.found ? [q.close ? T('Similar passage in your copy') : T('Found in your copy'), q.chapter].filter(Boolean).join(' · ') : q.found === false ? T('Not found in your copy') : T('Could not be checked in your copy');
        foot.append(el('span', 'book-meta', where));
        if (q.found) {
            const have = saved.get(book.id).has(quoteHighlight(book, q).id);
            const b = button(have ? T('Saved') : T('Save as highlight'), 'button-secondary btn-sm', () => save(book, q));
            b.disabled = have; foot.append(b);
        }
        row.append(foot);
        return row;
    }

    const askButton = (book) => button(book.briefing ? T('Ask again') : T('Ask about this book'), 'button-secondary btn-sm', () => ask(book));

    /** The first question about a book stands beside "Open book"; asking again stays under the answer. */
    const action = (book) => (book.briefing || busy.has(book.id) ? null : askButton(book));

    function block(book) {
        const box = el('div', 'book-brief');
        if (who === null) { who = ''; receiver().then((w) => { who = w; redraw(); }).catch(() => {}); }
        if (!saved.has(book.id)) {
            saved.set(book.id, new Set());
            store.forPage(BOOK_HOST + book.id).then((all) => { for (const h of all) if (!h.dismissed) saved.get(book.id).add(h.id); redraw(); }).catch(() => {});
        }
        if (busy.has(book.id)) { const s = el('p', 'book-meta', busy.get(book.id)); s.setAttribute('role', 'status'); box.append(s); return box; }
        const made = book.briefing;
        if (made && !made.known) box.append(el('p', 'book-meta', T('The model does not know this book.')));
        if (made && made.known) {
            if ((made.tags || []).length) { const row = el('div', 'card-tags'); for (const name of new Set(made.tags.map((t) => topicLabel(t, uiLocale())))) row.append(el('span', 'tag-chip', name)); box.append(row); }
            box.append(el('p', 'book-about', made.about));
            if ((made.ideas || []).length) { const ul = el('ul', 'book-ideas'); for (const i of made.ideas) ul.append(el('li', '', i)); box.append(ul); }
            if (made.audience) box.append(el('p', 'book-meta', made.audience));
            if ((made.quotes || []).length) { const ul = el('ul', 'book-quotes'); for (const q of made.quotes) ul.append(quoteRow(book, q)); box.append(ul); }
            else box.append(el('p', 'book-meta', T('The model named no quotes from this book.')));
            box.append(el('p', 'book-meta', T('From the model’s knowledge, not from reading your copy.')));
        }
        if (made) { const foot = el('div', 'book-actions'); foot.append(askButton(book)); box.append(foot); }
        box.append(el('p', 'book-meta', who ? T('Only the title, author and language of the book are sent, to {who}.', { who }) : T('Only the title, author and language of the book are sent.')));
        return box;
    }

    return { action, block };
}
