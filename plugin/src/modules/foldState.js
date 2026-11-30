// foldState.js — which of an article's rows (summary, ask, links, notes) the reader keeps open: one memory for the article
// view and the reading view. Remembered on this device; without storage it lasts as long as the page.
const KEY = 'aish.detailOpen';
const open = new Set((() => { try { const v = JSON.parse(localStorage.getItem(KEY) || '[]'); return Array.isArray(v) ? v : []; } catch (_) { return []; } })());
export const isKeptOpen = (name) => open.has(name);
export function keepOpen(name, on) {
    if (on) open.add(name); else open.delete(name);
    try { localStorage.setItem(KEY, JSON.stringify([...open])); } catch (_) { /* a per-viewer convenience only */ }
}
