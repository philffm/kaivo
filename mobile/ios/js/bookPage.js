// The reading view of a book in the app: the extension's own (plugin/src/modules/bookReader.js, loaded from the extension
// inside the app), in a web view. The book, its highlights and the place come from and go to Swift (App/Books/BookReader.swift).
import { loadDictionary } from './modules/i18n.js';
import { SK } from './modules/storageKeys.js';
import { openBookReader } from './modules/bookReader.js';

const ask = (message) => window.webkit.messageHandlers.kaivo.postMessage(message);

try {
    await loadDictionary(navigator.language);
    const { card, marks, sizes, frame } = await ask({ what: 'open' });
    // the room the app's bars and the device's corners take: the text keeps clear of them whether the bars show or not
    const room = (f) => { for (const side of ['top', 'right', 'bottom', 'left']) document.documentElement.style.setProperty('--app-' + side, ((f && f[side]) || 0) + 'px'); };
    room(frame);
    const host = { state: (now) => ask({ what: 'state', now }), turned: () => ask({ what: 'turned' }), tap: () => ask({ what: 'tap' }) };
    // places and the look are the app's: the look is the one its articles are set in
    const storage = {
        get: (keys, done) => { const [key] = Object.keys(keys); ask({ what: key === SK.readerLook ? 'look' : 'places' }).then((value) => done({ [key]: value || null })); },
        set: (items) => { if (items[SK.readerLook]) ask({ what: 'keepLook', look: items[SK.readerLook] }); else ask({ what: 'keep', places: items[SK.bookPlaces] }); },
    };
    const highlights = { forPage: async () => marks.highlights, apply: (ops) => ask({ what: 'mark', ops }) };
    const book = await openBookReader(card, async () => (await fetch('book.epub')).blob(), { storage, highlights, sizes, host, readOnly: !marks.writes, tell: () => {}, onClose: () => ask({ what: 'close' }) });
    window.kaivoBook = { ...book, room: (f) => { room(f); book.look(); } };
    // words selected with Apple Pencil are highlighted when the pencil lifts, without the menu
    if (marks.writes) {
        let pen = false, settle = 0;
        const done = (wait) => { clearTimeout(settle); settle = setTimeout(() => { pen = false; if (!(window.getSelection()?.isCollapsed ?? true)) book.highlight(); }, wait); };
        const isPen = (e) => e.pointerType === 'pen' || [...(e.changedTouches || [])].some((t) => t.touchType === 'stylus');
        document.addEventListener('pointerdown', (e) => { pen = e.pointerType === 'pen'; clearTimeout(settle); }, true);
        document.addEventListener('touchstart', (e) => { if (isPen(e)) { pen = true; clearTimeout(settle); } }, true);
        for (const lift of ['pointerup', 'pointercancel', 'touchend']) document.addEventListener(lift, (e) => { if (isPen(e)) done(150); }, true);
        document.addEventListener('selectionchange', () => { if (pen) done(600); });
    }
    ask({ what: 'ready' });
} catch (e) {
    console.error(e);
    ask({ what: 'failed', message: String((e && e.message) || e) });
}
