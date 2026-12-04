// The reading view of a book in the app: the extension's own (plugin/src/modules/bookReader.js, loaded from the extension
// inside the app), in a web view. The book, its highlights and the place come from and go to Swift (App/Books/BookReader.swift).
import { loadDictionary } from './modules/i18n.js';
import { SK } from './modules/storageKeys.js';
import { openBookReader } from './modules/bookReader.js';

const ask = (message) => window.webkit.messageHandlers.kaivo.postMessage(message);

try {
    await loadDictionary(navigator.language);
    const { card, marks } = await ask({ what: 'open' });
    const storage = {
        get: (_, done) => { ask({ what: 'places' }).then((places) => done({ [SK.bookPlaces]: places || {} })); },
        set: (items) => { ask({ what: 'keep', places: items[SK.bookPlaces] }); },
    };
    const highlights = { forPage: async () => marks.highlights, apply: (ops) => ask({ what: 'mark', ops }) };
    await openBookReader(card, async () => (await fetch('book.epub')).blob(), { storage, highlights, readOnly: !marks.writes, tell: () => {}, onClose: () => ask({ what: 'close' }) });
} catch (e) {
    console.error(e);
    ask({ what: 'failed', message: String((e && e.message) || e) });
}
