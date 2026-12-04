// The bottom fields in Chromium (dev build): History's and Feeds' search look like the note composer's pill, also with picked topics.
// Usage: node plugin/tests/e2e/search-pill.e2e.cjs plugin/dev/aish-extension-chrome [shotDir]
const { chromium } = require(process.env.PLAYWRIGHT || '/opt/npm-tools/node_modules/playwright');
const path = require('path'), fs = require('fs'), os = require('os'), assert = require('assert');
(async () => {
  const ext = path.resolve(process.argv[2] || 'plugin/dev/aish-extension-chrome'), shots = process.argv[3];
  const ctx = await chromium.launchPersistentContext(fs.mkdtempSync(path.join(os.tmpdir(), 'pw-sp-')), { headless: false, args: ['--headless=new', `--disable-extensions-except=${ext}`, `--load-extension=${ext}`, '--no-sandbox'], viewport: { width: 420, height: 700 } });
  let sw = ctx.serviceWorkers()[0]; if (!sw) sw = await ctx.waitForEvent('serviceworker');
  const id = new URL(sw.url()).host;
  await sw.evaluate(() => chrome.storage.sync.set({ onboardingComplete: true, onboardingDone: true }));
  const p = await ctx.newPage(); const errs = []; p.on('pageerror', (e) => errs.push(e.message));
  const look = async (name, sel, hash) => {
    await p.goto(`chrome-extension://${id}/popup.html?surface=tab&v=${name}#${hash}`); await p.waitForTimeout(1800);
    await p.evaluate(() => document.activeElement && document.activeElement.blur()); await p.waitForTimeout(400);
    const r = await p.evaluate((sel) => { const e = document.querySelector(sel), c = getComputedStyle(e), r = e.getBoundingClientRect();
      return { height: Math.round(r.height), top: Math.round(r.y), left: Math.round(r.x), radius: c.borderRadius, background: c.backgroundColor, border: c.borderTopWidth + ' ' + c.borderTopColor, blur: c.backdropFilter }; }, sel);
    if (shots) await p.screenshot({ path: path.join(shots, name + '.png') });
    return r;
  };
  const notes = await look('notes', '#notesDock .composer-pill, #notesComposer .composer-pill', 'notes');
  const history = await look('history', '#historyDock #searchInput', 'history');
  const feeds = await look('feeds', '#feedDock #feedSearch', 'feeds');
  assert.deepEqual(history, notes, 'History');
  assert.deepEqual(feeds, notes, 'Feeds');
  // a wide window: the field stays at the bottom, and is the same pill
  await p.setViewportSize({ width: 1280, height: 800 });
  const flat = ({ height, radius, background, border, blur }) => ({ height, radius, background, border, blur });
  assert.deepEqual(flat(await look('history-wide', '#searchInput', 'history')), flat(notes), 'History, wide');
  assert.deepEqual(flat(await look('feeds-wide', '#feedSearch', 'feeds')), flat(notes), 'Feeds, wide');
  for (const [n, sel, hash] of [['history-low', '#historyDock #searchInput', 'history'], ['feeds-low', '#feedDock #feedSearch', 'feeds']]) assert((await look(n, sel, hash)).top > 800 * 0.7, n + ': at the bottom');
  assert.deepEqual(errs, []);
  console.log('E2E search-pill OK', JSON.stringify(notes));
  await ctx.close();
})().catch((e) => { console.error(e); process.exit(1); });
