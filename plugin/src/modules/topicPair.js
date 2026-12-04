// topicPair.js — one or two topics picked as a filter (a bubble on the home page, or one dragged onto another). Pure: the home page
// counts with it and History filters with it, so the number on the choice and the list behind it always agree.
// A pick is { mode: 'and' | 'or', topics: [tag as saved] }; `tagId` is graphGaps.js' tagIdOf, so a topic is the same one as in the bubbles.

export function withTopics(articles, pick, tagId) {
    if (!pick || !pick.topics.length) return articles || [];
    const want = pick.topics.map(tagId);
    return (articles || []).filter((a) => {
        const has = new Set((a.tags || []).map(tagId));
        return pick.mode === 'or' ? want.some((id) => has.has(id)) : want.every((id) => has.has(id));
    });
}

/** The app screen for a pick: history/topics/<mode>/<tag>,<tag> (encodeURIComponent encodes commas and slashes). */
export const topicRoute = (mode, topics) => 'history/topics/' + (mode === 'or' ? 'or' : 'and') + '/' + topics.map(encodeURIComponent).join(',');

export function parseTopicRoute(mode, list) {
    let topics = [];
    try { topics = String(list || '').split(',').filter(Boolean).slice(0, 2).map(decodeURIComponent); } catch (_) { return null; }
    return topics.length ? { mode: mode === 'or' ? 'or' : 'and', topics } : null;
}

// The pick is made in the article list; the books above it follow it.
let current = null;
const followers = new Set();
export function announcePick(pick) { current = pick; for (const f of followers) f(pick); }
export function followPick(f) { followers.add(f); f(current); }

/** The books the pick and the search field leave. A book's topics are its briefing's; `matches(tag, text)` as for articles. */
export function narrowBooks(books, pick, text, tagId, matches) {
    const tagged = withTopics(books.map((book) => ({ book, tags: (book.briefing && book.briefing.tags) || [] })), pick, tagId);
    const q = String(text || '').trim().toLowerCase();
    return tagged.filter(({ book, tags }) => !q || [book.title, ...(book.authors || [])].join(' ').toLowerCase().includes(q) || tags.some((t) => matches(t, q))).map((t) => t.book);
}
