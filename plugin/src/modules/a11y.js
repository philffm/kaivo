// Display & reading preferences (Settings › Appearance & Language).
// Everything defaults to "follow the system"; only explicit choices are stored.
import { SCHEMES, DESIGNS, normalizeAppearance, appearanceAttrs } from './appearance.js';
export { SCHEMES, DESIGNS, normalizeAppearance, appearanceAttrs };
export const TEXT_SCALE_MIN = 85, TEXT_SCALE_MAX = 150;

export function clampScale(v) {
    const n = Math.round(Number(v));
    if (!Number.isFinite(n)) return 100;
    return Math.min(TEXT_SCALE_MAX, Math.max(TEXT_SCALE_MIN, n));
}

/** Applies theme + a11y preferences to <html>. Safe to call repeatedly. */
export function applyA11y(cfg = {}, root = document.documentElement) {
    const a = appearanceAttrs(cfg);
    for (const [attr, v] of [['data-theme', a.theme], ['data-design', a.design], ['data-scheme', a.scheme]]) { if (v) root.setAttribute(attr, v); else root.removeAttribute(attr); }
    const scale = clampScale(cfg.textScale || 100);
    if (scale === 100) root.style.removeProperty('--text-scale'); else root.style.setProperty('--text-scale', String(scale / 100));
    if (cfg.lineSpacing === 'compact' || cfg.lineSpacing === 'relaxed') root.setAttribute('data-line', cfg.lineSpacing); else root.removeAttribute('data-line');
    if (cfg.readableFont) root.setAttribute('data-font', 'readable'); else root.removeAttribute('data-font');
    if (cfg.fontStyle === 'sans') root.setAttribute('data-fontstyle', 'sans'); else root.removeAttribute('data-fontstyle');   // serif or sans-serif (the home page; serif is the default there)
    // Symbol style: emoji (default) or the SVG icon set; every icon carries both, CSS shows one (see modules/icons.js).
    root.setAttribute('data-icon-style', cfg.iconStyle === 'emoji' ? 'emoji' : 'icons');
    if (cfg.reduceMotion) root.setAttribute('data-motion', 'reduce'); else root.removeAttribute('data-motion');
    remember(cfg, root);
}

const LOOK_KEY = 'aish:look';
const LOOK_ATTRS = ['data-theme', 'data-design', 'data-scheme', 'data-line', 'data-font', 'data-fontstyle', 'data-icon-style', 'data-motion'];
/** Keeps what was just put on this page's <html> for themeBoot.js, which applies it before the next opening paints. */
function remember(cfg, root) {
    try {
        if (root !== globalThis.document?.documentElement || /^https?:$/.test(globalThis.location?.protocol)) return;   // our own pages only
        const store = globalThis.localStorage;
        const old = JSON.parse(store.getItem(LOOK_KEY) || 'null');
        const attrs = {};
        for (const name of LOOK_ATTRS) { const v = root.getAttribute(name); if (v !== null) attrs[name] = v; }
        // a caller that does not know the home page's font choice must not drop it
        if (!('fontStyle' in cfg) && old?.attrs?.['data-fontstyle']) attrs['data-fontstyle'] = old.attrs['data-fontstyle'];
        store.setItem(LOOK_KEY, JSON.stringify({ attrs, scale: root.style.getPropertyValue('--text-scale') }));
    } catch (_) { /* storage blocked or full: only the first paint misses the look */ }
}

/** "Light" / "Dark" as the system currently asks for it (for the "following your system" hint). */
export function systemTheme(win = window) {
    try { return win.matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light'; } catch (_) { return 'light'; }
}
export function systemReducesMotion(win = window) {
    try { return !!win.matchMedia('(prefers-reduced-motion: reduce)').matches; } catch (_) { return false; }
}
