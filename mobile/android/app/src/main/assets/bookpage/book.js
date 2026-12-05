// The reading view of a book in the Android app: the extension's own (plugin/src/modules/bookReader.js, copied into the app by
// the build). The book, its highlights, the place and the look come from and go to the app (BookActivity.kt).
import { loadDictionary } from './modules/i18n.js';
import { openBookReader } from './modules/bookReader.js';

const waiting = new Map();
let asked = 0;
window.__kaivoReply = (id, ok, text) => {
    const [done, failed] = waiting.get(id) || [];
    waiting.delete(id);
    if (!done) return;
    const answer = JSON.parse(text);
    if (ok) done(answer.value); else failed(new Error(answer.error));
};
const ask = (message) => new Promise((done, failed) => { waiting.set(++asked, [done, failed]); window.KaivoHost.ask(asked, JSON.stringify(message)); });

try {
    await loadDictionary(navigator.language);
    const { card, highlights, writes } = await ask({ what: 'open' });
    const storage = {
        get: (keys, done) => ask({ what: 'get' }).then((all) => done(Object.fromEntries(Object.entries(keys).map(([k, v]) => [k, k in all ? all[k] : v])))),
        set: (items) => { ask({ what: 'set', items }); },
    };
    const store = { forPage: async () => highlights, apply: (ops) => ask({ what: 'mark', ops }) };
    window.kaivoBook = await openBookReader(card, async () => (await fetch('book.epub')).blob(), { storage, highlights: store, readOnly: !writes, tell: () => {}, onClose: () => ask({ what: 'close' }) });
} catch (e) {
    console.error(e);
    ask({ what: 'failed', message: String((e && e.stack) || e) });
    const note = document.createElement('p'); note.className = 'book-failed'; note.textContent = 'This book could not be opened.';
    document.body.append(note);
}
