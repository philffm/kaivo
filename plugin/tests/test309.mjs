// Feeds: back from Day to Feed the newest day means the very top, and the top bar never hides before the list has moved
// by the bar's height (else it leaves an empty hole).
import { setup, imp, tick } from './harness.mjs'; import assert from 'assert';
const now = Date.now(), day = 864e5;
const { store, w } = setup({});
const d = w.document;
store['feeds:subs'] = [{ id: 's1', url: 'https://a/f', title: 'Alpha', lastFetched: now }];
store['feeds:items'] = Array.from({ length: 6 }, (_, i) => ({ id: 'i' + i, feedId: 's1', title: 'Item ' + i, link: 'https://a/' + i, published: now - Math.floor(i / 3) * day - i * 1000, read: false }));
store['feeds:settings'] = { refreshMinutes: 0 };
const fm = await imp('modules/feedManager.js');
const ui = { showToast() {}, showScreen() {} };
fm.initFeedManager(ui); await fm.onFeedsScreenShown(ui); await tick(80);
const screen = d.getElementById('feedsScreen'), bar = d.getElementById('feedControls');
let top = 0; Object.defineProperty(screen, 'scrollTop', { configurable: true, get: () => top, set: (v) => { top = v; } });
const jumps = []; w.HTMLElement.prototype.scrollIntoView = function () { jumps.push(this.dataset.day); top = 600; };
const tab = (k) => d.querySelector(`.feed-scope-btn[data-scope="${k}"]`);
// no layout in jsdom: the day headings lie 1000 px apart, the list has moved up by `read` px
let read = 0; w.HTMLElement.prototype.getBoundingClientRect = function () { const heads = [...d.querySelectorAll('.feed-day[data-day]')], i = heads.indexOf(this), y = i < 0 ? 0 : i * 1000 - read; return { top: y, bottom: y + 40, left: 0, right: 0, width: 0, height: 40 }; };
tab('day').click(); await tick(60); top = 240; bar.classList.add('scroll-hidden');
tab('feed').click(); await tick(60);
assert.equal(top, 0, 'the newest day: the top itself'); assert.equal(jumps.length, 0); assert(!bar.classList.contains('scroll-hidden'), 'the bar is there');
// an older day that was being read: back to its heading
read = 1100; tab('day').click(); await tick(60); read = 0; tab('feed').click(); await tick(60);
assert.equal(jumps.length, 1, 'to the heading of that day');
// the bar hides only once the list has moved further than it is high
Object.defineProperty(bar, 'offsetHeight', { configurable: true, get: () => 150 });
for (const until = Date.now() + 1300; Date.now() < until;) await tick(50);   // by the clock: the test's timers run faster
const scrollTo = (y) => { top = y; screen.dispatchEvent(new w.Event('scroll')); };
scrollTo(0); scrollTo(100); assert(!bar.classList.contains('scroll-hidden'), 'not yet: no hole');
scrollTo(400); assert(bar.classList.contains('scroll-hidden'));
scrollTo(380); assert(!bar.classList.contains('scroll-hidden'), 'back on the way up');
scrollTo(500); scrollTo(120); assert(!bar.classList.contains('scroll-hidden'));
{   // the iPhone has no header: that holds with the light theme chosen, whose token block names the height again
  const css = (await import('node:fs')).readFileSync(new URL('../src/styles.css', import.meta.url), 'utf8');
  const light = css.indexOf(":root[data-theme='light'] {"), compact = css.indexOf(':root[data-compact] { --header-h: 0px; }');
  assert(light >= 0 && compact > light && !/\nhtml\[data-compact\] \{ --header-h/.test(css), 'same weight, and later');
}
console.log('TEST 309 OK'); process.exit(0);
