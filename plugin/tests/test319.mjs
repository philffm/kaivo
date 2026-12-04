// The header's bars are told by a class, and no :has() may look into a style attribute below its element: WebKit then checks
// the whole page again on every style change (seconds for one search in a library of a few hundred articles).
import { setup, imp, tick } from './harness.mjs'; import assert from 'assert'; import fs from 'fs';
const { w } = setup({});
const css = fs.readFileSync(new URL('../src/styles.css', import.meta.url), 'utf8').replace(/\/\*[\s\S]*?\*\//g, '');
const deep = [...css.matchAll(/:has\((?!\s*>)[^{};]*?\[style/g)].map((m) => css.slice(m.index, m.index + 90));
assert.deepEqual(deep, [], 'a :has() over [style] only for a direct child');
assert(css.includes('#historyTopBar:not(.scroll-hidden, .bar-gone)') && css.includes('#detailTopBar:not(.scroll-hidden, .bar-gone)'));
w.document.body.innerHTML = '<div class="screen-container"></div><div id="historyTopBar" style="display:flex"></div><div id="detailTopBar" style="display:none"></div>';
const UIManager = (await imp('modules/uiManager.js')).default;
new UIManager();
const [list, detail] = ['historyTopBar', 'detailTopBar'].map((id) => w.document.getElementById(id));
assert.deepEqual([list.classList.contains('bar-gone'), detail.classList.contains('bar-gone')], [false, true]);
list.style.display = 'none'; detail.style.display = 'flex'; await tick(20);
assert.deepEqual([list.classList.contains('bar-gone'), detail.classList.contains('bar-gone')], [true, false]);
console.log('t319 ok');
