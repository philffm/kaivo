// "Open in new tab" in the popup opens the home page.
// Usage: node plugin/tests/e2e/open-home.e2e.cjs plugin/dev/aish-extension-chrome
const { chromium } = require(process.env.PLAYWRIGHT || '/opt/npm-tools/node_modules/playwright');
const path = require('path'), fs = require('fs'), os = require('os'), assert = require('assert');
(async () => {
  const ext = path.resolve(process.argv[2] || 'plugin/dev/aish-extension-chrome');
  const ctx = await chromium.launchPersistentContext(fs.mkdtempSync(path.join(os.tmpdir(), 'pw-oh-')), { headless: false, args: ['--headless=new', `--disable-extensions-except=${ext}`, `--load-extension=${ext}`, '--no-sandbox'] });
  let sw = ctx.serviceWorkers()[0]; if (!sw) sw = await ctx.waitForEvent('serviceworker');
  const id = new URL(sw.url()).host;
  await sw.evaluate(() => chrome.storage.sync.set({ onboardingComplete: true, onboardingDone: true }));
  const p = await ctx.newPage(); const errs = []; p.on('pageerror', (e) => errs.push(e.message));
  await p.goto(`chrome-extension://${id}/popup.html`); await p.waitForTimeout(1200);
  const opened = ctx.waitForEvent('page', { predicate: (x) => x !== p, timeout: 8000 });
  await p.evaluate(() => document.getElementById('openTabButton').click());
  const h = await opened; await h.waitForLoadState(); h.on('pageerror', (e) => errs.push(e.message)); await h.waitForTimeout(1000);
  assert.equal(h.url(), `chrome-extension://${id}/home.html`);
  assert(await h.evaluate(() => !!document.getElementById('hmDock')), 'the home page is there');
  assert.deepEqual(errs, []);
  await ctx.close(); console.log('E2E open-home OK');
})().catch((e) => { console.error(e); process.exit(1); });
