// searchDock.js — Feeds and History: the search field with Graph and Analytics sits at the bottom, above the dock, where
// Summarize and Notes have their fields. The row only moves: the same elements with the same listeners. Where the screen is
// split into panes (wide windows) it goes back above its list; the iPhone layout keeps its own bar (compactNav.js).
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
        const place = () => {
            const down = !screen.classList.contains('ws-active'), what = items();
            if (down === (what[0].parentElement === dock)) return;
            (down ? dock : home).append(...what);
            if (down) doc.body.dataset[cfg.key] = '1'; else delete doc.body.dataset[cfg.key];
        };
        new Observer(place).observe(screen, { attributes: true, attributeFilter: ['class'] });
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
