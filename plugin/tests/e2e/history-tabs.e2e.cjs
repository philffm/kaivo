// History tabs in Chromium (dev build): a tab, also the current one, closes Graph / Analytics and leads back to the list.
// Usage: node plugin/tests/e2e/history-tabs.e2e.cjs plugin/dev/aish-extension-chrome
const { chromium } = require(process.env.PLAYWRIGHT || '/opt/npm-tools/node_modules/playwright');
const path = require('path'), fs = require('fs'), os = require('os'), assert = require('assert');
const TAGS = [['sleep', 'memory', 'research'], ['sleep', 'health'], ['memory', 'learning'], ['learning', 'school', 'research'], ['health', 'food'], ['food', 'climate'], ['climate', 'energy'], ['energy', 'policy'], ['policy', 'school'], ['memory', 'sleep', 'health']];
(async () => {
  const ext = path.resolve(process.argv[2] || 'plugin/dev/aish-extension-chrome');
  const shots = process.argv[3];
  const dark = process.argv.includes('--dark');
  const ctx = await chromium.launchPersistentContext(fs.mkdtempSync(path.join(os.tmpdir(), 'pw-ht-')), { headless: false, args: ['--headless=new', `--disable-extensions-except=${ext}`, `--load-extension=${ext}`, '--no-sandbox'], viewport: { width: 760, height: 640 }, deviceScaleFactor: 2, colorScheme: dark ? 'dark' : 'light' });
  let sw = ctx.serviceWorkers()[0]; if (!sw) sw = await ctx.waitForEvent('serviceworker');
  const id = new URL(sw.url()).host;
  await sw.evaluate(async (TAGS) => {
    const now = Date.now();
    const arts = TAGS.map((tags, i) => ({ id: 'a' + i, title: 'Article ' + (i + 1) + ' about ' + tags[0], url: 'https://example.com/' + i, summary: '<p>Summary ' + i + '</p>', tags, timestamp: new Date(now - i * 20 * 864e5).toISOString(), opened: i % 3 === 0, ...(i < 3 ? { paperOverride: 'yes' } : {}) }));
    await chrome.storage.local.set({ 'articles:index': arts });
    for (const a of arts) await chrome.storage.local.set({ ['article:' + a.id]: a });
    await chrome.storage.sync.set({ onboardingComplete: true, onboardingDone: true, iconStyle: 'icons' });
  }, TAGS);
  const p = await ctx.newPage(); const errs = []; p.on('pageerror', (e) => errs.push(e.message));
  await p.goto(`chrome-extension://${id}/popup.html`); await p.waitForTimeout(1200);
  await p.evaluate(() => { document.querySelector('[data-screen="history"], #historyTab, #tabHistory')?.click(); });
  await p.waitForTimeout(600);
  await p.evaluate(() => document.getElementById('graphToggleBtn')?.click());
  await p.waitForSelector('#graphContainer .graph-tools', { timeout: 8000 });
  await p.waitForTimeout(1500);
  const g = (fn) => p.evaluate(fn);
  // A History tab leads back to the list, from Graph and from Analytics; the current tab does too.
  const state = () => g(() => { const shown = (i) => document.getElementById(i).style.display === 'block'; return { graph: shown('graphContainer'), report: shown('reportContainer'), list: shown('articleList'),
    pressed: ['graphToggleBtn', 'reportToggleBtn'].some((i) => document.getElementById(i).getAttribute('aria-pressed') === 'true') }; });
  const listOnly = { graph: false, report: false, list: true, pressed: false };
  const tabRuns = [];
  for (const [btn, tab] of [['graphToggleBtn', 'read'], ['graphToggleBtn', null], ['reportToggleBtn', 'inbox'], ['reportToggleBtn', null]]) {
    await p.evaluate((b) => { const open = ['graphContainer', 'reportContainer'].some((i) => document.getElementById(i).style.display === 'block'); if (!open) document.getElementById(b).click(); }, btn);
    await p.waitForTimeout(500);
    const before = await state();
    await p.evaluate((t) => (t ? document.querySelector(`.history-tab[data-tab="${t}"]`) : document.querySelector('.history-tab.on')).click(), tab);
    await p.waitForTimeout(500);
    tabRuns.push({ btn, tab: tab || 'current', before, after: await state() });
  }
  console.log(JSON.stringify({ tabRuns, errs }));
  for (const r of tabRuns) { assert(!r.before.list && r.before.pressed, `${r.btn} open before ${r.tab}`); assert.deepEqual(r.after, listOnly, `${r.btn} closed by ${r.tab} tab`); }
  assert.deepEqual(errs, []);
  await ctx.close(); console.log('E2E history-tabs OK');
})().catch((e) => { console.error(e); process.exit(1); });
