// Search dock: Feeds, History and Notes keep their field at the bottom, with its ✕, also in the split layout;
// an open article hides History's.
import { setup, imp, tick, SRC } from './harness.mjs'; import assert from 'assert'; import fs from 'fs'; import path from 'path';
const { w } = setup({});
const d = w.document;
d.documentElement.innerHTML = fs.readFileSync(path.join(SRC, 'popup.html'), 'utf8').replace(/^[\s\S]*?<html[^>]*>/i, '').replace(/<\/html>[\s\S]*$/i, '').replace(/<script[\s\S]*?<\/script>/g, '');
globalThis.MutationObserver = w.MutationObserver;
const $ = (id) => d.getElementById(id);
(await imp('modules/searchField.js')).initSearchFields(d);
(await imp('modules/searchDock.js')).initSearchDocks(d);
const feed = $('feedDock'), hist = $('historyDock');
assert.deepEqual([...feed.children].map((e) => e.id || e.className), ['search-wrap', 'feedGraphBtn', 'feedInsightsBtn']);
assert(feed.querySelector('.search-wrap > #feedSearch') && feed.querySelector('.search-wrap .search-clear'), 'the feed field came with its ✕');
assert(!$('feedToolbar').querySelector('.search-wrap, .search-clear'), 'nothing left behind');
const input = $('feedSearch'); input.value = 'x'; input.dispatchEvent(new w.Event('input'));
assert(!feed.querySelector('.search-clear').hidden); feed.querySelector('.search-clear').click(); assert.equal(input.value, '');
assert.deepEqual([...hist.children].map((e) => e.id), ['searchInputWrap', 'graphToggleBtn', 'reportToggleBtn']);
assert(d.body.dataset.dockFeeds && d.body.dataset.dockHistory);
// split panes: the fields stay at the bottom
$('feedsScreen').classList.add('ws-active'); await tick(30);
assert(feed.querySelector('#feedSearch') && d.body.dataset.dockFeeds, 'always at the bottom');
$('feedsScreen').classList.remove('ws-active'); await tick(30);
// the field of Notes, made when Notes is first drawn, leaves its screen (which carries a transform) as soon as it is there
const field = d.createElement('div'); field.className = 'controls-bar notes-dock notes-composer'; $('notesRoot').append(field); await tick(30);
assert.equal(field.parentElement, d.body);
// an open article
$('historyTopBar').style.display = 'none'; await tick(30); assert(d.body.classList.contains('history-detail'));
$('historyTopBar').style.display = 'flex'; await tick(30); assert(!d.body.classList.contains('history-detail'));
const css = fs.readFileSync(path.join(SRC, 'styles.css'), 'utf8');
assert(/body\[data-dock-history\] #historyTopBar \.history-tabs \{ margin-top: 0; \}/.test(css), 'no room kept for the search row above the tabs');
assert(!/\.feed-stack-rows \{[^}]*border-left/.test(css), 'similar items carry no side stripe');
// the four fields at the bottom sit alike: 10px above the navigation, ending 6px (the scrollbar) further in on the right
assert(/\.search-dock \{[^}]*bottom: calc\(var\(--bottom-nav-height\) \+ var\(--bottom-nav-gap\)\);[^}]*padding: 18px calc\(var\(--spacing-s-4\) \+ 6px\) 10px var\(--spacing-s-4\)/.test(css));
assert(/#mainScreen \.controls-bar:not\(\.notes-dock\) \{ bottom: calc\(var\(--bottom-nav-space\) \+ 10px\); padding-right: calc\(var\(--spacing-s-4\) \+ 6px\); \}/.test(css));
assert($('mainScreen').querySelector('.controls-bar'), 'the Summarize composer is the bar that rule means');
assert(/body\[data-host='sheet'\]:not\(:has\(\.header \.ws-seg:not\(\[hidden\]\)\)\) \.header \{ display: none; \}/.test(css), 'in the home window no empty header lies over the content');
assert(!/\.tabbar-btn\.(on|active)[^{]*\{[^}]*font-weight/.test(css), 'the open tab is not set heavier: the row would shift');
console.log('TEST 308 OK'); process.exit(0);
