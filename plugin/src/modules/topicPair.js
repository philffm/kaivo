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
