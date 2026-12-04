// searchDock.js — the fields stand at the bottom, above the dock, also in the split view: the search of Feeds and the Library
// with Graph and Analytics, and the field of Notes. They only move: the same elements with the same listeners. Outside the
// screens, because those carry a transform and a fixed bar inside one scrolls along. The iPhone layout keeps its own bar
// (compactNav.js).
const DOCKS = [
    { screen: 'historyScreen', key: 'dockHistory', id: 'historyDock', home: 'historyTopRow', items: ['searchInputWrap', 'graphToggleBtn', 'reportToggleBtn'] },
    { screen: 'feedsScreen', key: 'dockFeeds', id: 'feedDock', home: 'feedToolbar', items: ['feedSearch', 'feedGraphBtn', 'feedInsightsBtn'] },
];

export function initSearchDocks(doc = document) {
    const $ = (id) => doc.getElementById(id), Observer = doc.defaultView.MutationObserver;
    for (const cfg of DOCKS) {
        const screen = $(cfg.screen), home = $(cfg.home);
        // a field with its ✕ moves as one: searchField.js puts both into a .search-wrap
        const items = () => cfg.items.map($).filter(Boolean).map((e) => e.closest('.search-wrap') || e);
        if (!screen || !home || !items().length || $(cfg.id)) continue;
        const dock = doc.createElement('div'); dock.id = cfg.id; dock.className = 'search-dock'; dock.setAttribute('role', 'search');
        doc.body.append(dock);   // outside the screens: those slide (a transform), and inside one a fixed bar would scroll along
        dock.append(...items());
        doc.body.dataset[cfg.key] = '1';
    }
    // the field of Notes is made when Notes is first drawn: it moves down as soon as it is there
    const notes = $('notesRoot');
    if (notes) {
        const place = () => { const field = notes.querySelector(':scope > .notes-composer'); if (field) doc.body.append(field); };
        new Observer(place).observe(notes, { childList: true });
        place();
    }
    // an open article has its own bar: History's search leaves with the list's top bar
    const top = $('historyTopBar');
    if (top) {
        const paint = () => doc.body.classList.toggle('history-detail', top.style.display === 'none');
        new Observer(paint).observe(top, { attributes: true, attributeFilter: ['style'] });
        paint();
    }
}
