// modules/bookPaging.js — the arithmetic of the book reader (bookReader.js): which key does what, how many pages a chapter
// has, and where in its text the reader is. A place is a count of characters from the chapter's start: it stays the same when
// pages, scrolling, the text size or the width of the window change. Marks do not change it, they only split text nodes.

export const SIZES = [0.9, 1, 1.12, 1.25, 1.4, 1.6];
export const DEFAULT_VIEW = { mode: 'pages', size: 2 };
export const cleanView = (v) => ({
    mode: v && v.mode === 'scroll' ? 'scroll' : 'pages',
    size: v && Number.isInteger(v.size) && v.size >= 0 && v.size < SIZES.length ? v.size : DEFAULT_VIEW.size,
});

/** What a key means in the reader, or null: then it keeps its own meaning (scrolling, typing, pressing a button). */
export function keyAction(e, mode) {
    if (e.key === 'Escape') return 'close';
    if (e.metaKey || e.ctrlKey || e.altKey) return null;
    const t = e.target || {}, tag = String(t.tagName || '');
    if (tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT' || t.isContentEditable) return null;
    if (tag === 'BUTTON' && (e.key === ' ' || e.key === 'Enter')) return null;
    const pages = mode === 'pages';
    switch (e.key) {
        case 'ArrowRight': return 'next';
        case 'ArrowLeft': return 'prev';
        case ' ': return pages ? (e.shiftKey ? 'prev' : 'next') : null;
        case 'PageDown': return pages ? 'next' : null;
        case 'PageUp': return pages ? 'prev' : null;
        case 'Home': return pages ? 'start' : null;
        case 'End': return pages ? 'end' : null;
        case '[': return 'prevChapter';
        case ']': return 'nextChapter';
        case 't': case 'T': return 'contents';
        case 'n': case 'N': return 'highlights';
        case '+': case '=': return 'bigger';
        case '-': return 'smaller';
        case 'h': case 'H': return 'mark';
        default: return null;
    }
}

/** How many pages the columns make: `extent` = width of all of them, `width` of one page, `gap` between pages. */
export const pageCount = (extent, width, gap) => Math.max(1, Math.ceil((extent + gap) / (width + gap) - 0.05));

/** The text nodes under `root` in reading order, each with the number of characters before it. */
export function textMap(root) {
    const nodes = [], starts = [];
    const walker = root.ownerDocument.createTreeWalker(root, 4);
    let length = 0;
    for (let n = walker.nextNode(); n; n = walker.nextNode()) { nodes.push(n); starts.push(length); length += n.nodeValue.length; }
    return { nodes, starts, length };
}

/** → { node, offset } of the character at `at`, or null beyond the text. */
export function pointAt(map, at) {
    if (at < 0 || at >= map.length) return null;
    let lo = 0, hi = map.nodes.length - 1;
    while (lo < hi) { const mid = (lo + hi + 1) >> 1; if (map.starts[mid] <= at) lo = mid; else hi = mid - 1; }
    return { node: map.nodes[lo], offset: at - map.starts[lo] };
}

/** The place of a node of the map. */
export const placeOf = (map, node) => { const i = map.nodes.indexOf(node); return i < 0 ? 0 : map.starts[i]; };

/**
 * The first character from which on `reached` holds, in reading order. probe(at) → something to judge, or null for a character
 * that takes no room (a line break in the markup): the next one that does speaks for it. → `length` when none.
 */
export function firstReached(length, probe, reached) {
    let lo = 0, hi = length;
    while (lo < hi) {
        const mid = (lo + hi) >> 1;
        let at = mid, seen = null;
        while (at < hi && (seen = probe(at)) === null) at++;
        if (seen === null || reached(seen)) hi = mid; else lo = at + 1;
    }
    for (let at = lo; at < length; at++) if (probe(at) !== null) return at;
    return lo;
}
