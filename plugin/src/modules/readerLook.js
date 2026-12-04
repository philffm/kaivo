// modules/readerLook.js — how texts are set for reading: one record for articles and books (storage key SK.readerLook).
// size = index into SIZES (CSS px), face, spacing (between lines), ground (the page behind the text) and mode (pages or
// scroll; '' = not chosen: books open in pages, articles scroll). The iPhone app has the same words (App/ReaderLook.swift).

export const SIZES = [15, 17, 19, 21, 24, 28];
export const FACES = ['serif', 'sans', 'easy', 'hanken'];
export const SPACINGS = ['tight', 'normal', 'airy'];
export const GROUNDS = ['auto', 'paper', 'white', 'dark'];
export const DEFAULT_LOOK = { size: 2, face: 'serif', spacing: 'normal', ground: 'auto', mode: '' };

const GROUND_OF_THEME = { auto: 'auto', light: 'white', sepia: 'paper', dark: 'dark' };   // the words of the read mode page before
export const themeOfGround = (ground) => ({ white: 'light', paper: 'sepia', dark: 'dark' }[ground] || 'auto');
const one = (list, v, or) => (list.includes(v) ? v : or);
const index = (v, count) => (Number.isInteger(v) && v >= 0 && v < count ? v : null);

/** A stored record made whole. Reads the older shapes too: { size, font, theme } of the read mode page, and bookView =
 * { mode, size } as the book reader kept it beside its places. sizes: another ladder of sizes (the app's own). */
export function cleanLook(raw, bookView, sizes = SIZES) {
    const r = raw && typeof raw === 'object' ? raw : {}, b = bookView && typeof bookView === 'object' ? bookView : {};
    const size = index(r.size, sizes.length) ?? index(b.size, sizes.length) ?? Math.min(DEFAULT_LOOK.size, sizes.length - 1);
    return {
        size,
        face: one(FACES, r.face ?? r.font, DEFAULT_LOOK.face),
        spacing: one(SPACINGS, r.spacing, DEFAULT_LOOK.spacing),
        ground: one(GROUNDS, r.ground ?? GROUND_OF_THEME[r.theme], DEFAULT_LOOK.ground),
        mode: one(['pages', 'scroll'], r.mode, one(['pages', 'scroll'], b.mode, '')),
        ...(Number.isFinite(r.dock) ? { dock: r.dock } : {}),   // the width of the app beside the read mode page, kept with it
    };
}
