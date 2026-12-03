// Home page window in Chromium (dev build): dragged by its title bar against the top edge it takes full size (with a preview while
// held there), dragged down again it floats; just below the edge it only floats. Arrow keys on the title do the same.
// Usage: node plugin/tests/e2e/dock-full.e2e.cjs plugin/dev/aish-extension-chrome [shotDir]
const { chromium } = require(process.env.PLAYWRIGHT || '/opt/npm-tools/node_modules/playwright');
const path = require('path'), fs = require('fs'), os = require('os'), assert = require('assert');
(async () => {
  const ext = path.resolve(process.argv[2] || 'plugin/dev/aish-extension-chrome'), shots = process.argv[3];
  const ctx = await chromium.launchPersistentContext(fs.mkdtempSync(path.join(os.tmpdir(), 'pw-dfl-')), { headless: false, args: ['--headless=new', `--disable-extensions-except=${ext}`, `--load-extension=${ext}`, '--no-sandbox'], viewport: { width: 1280, height: 860 } });
  let sw = ctx.serviceWorkers()[0]; if (!sw) sw = await ctx.waitForEvent('serviceworker');
  const id = new URL(sw.url()).host;
  await sw.evaluate(() => chrome.storage.sync.set({ onboardingComplete: true, onboardingDone: true }));
  const p = await ctx.newPage(); const errs = []; p.on('pageerror', (e) => errs.push(e.message));
  await p.goto(`chrome-extension://${id}/home.html`);
  await p.click('.dsheet-nav button[data-screen="history"]');
  await p.waitForSelector('iframe.dsheet-frame'); await p.waitForTimeout(1500);
  const state = () => p.evaluate(() => document.querySelector('.dsheet-handle').closest('[data-state]').dataset.state);
  const grip = async () => { await p.waitForTimeout(600); const r = await p.locator('.dsheet-handle').boundingBox(); return { x: r.x + r.width / 2, y: r.y + r.height / 2 }; };
  const drag = async (x, y, shot) => { const a = await grip(); await p.mouse.move(a.x, a.y); await p.mouse.down(); await p.mouse.move(x, y, { steps: 12 });
    const where = await p.evaluate(() => { const s = document.querySelector('.dsheet-snap'); return s.hidden ? '' : s.dataset.where; });
    if (shot && shots) await p.screenshot({ path: path.join(shots, shot + '.png') });
    await p.mouse.up(); await p.waitForTimeout(500); return where; };

  assert.equal(await drag(640, 400), '', 'no preview in the middle'); assert.equal(await state(), 'float');
  assert.equal(await drag(640, 20), '', 'near the top it still only floats'); assert.equal(await state(), 'float');
  assert.equal(await drag(640, 0, 'top-preview'), 'full', 'preview at the top edge'); assert.equal(await state(), 'full');
  if (shots) { await p.waitForTimeout(500); await p.screenshot({ path: path.join(shots, 'full.png') }); }
  await drag(640, 300); assert.equal(await state(), 'float', 'dragged down it floats again');
  await drag(2, 2); assert.equal(await state(), 'left', 'a corner belongs to the side');
  await drag(640, 300); assert.equal(await state(), 'float');
  await p.focus('.dsheet-handle');
  for (let i = 0; i < 40 && (await state()) === 'float'; i++) await p.keyboard.press('ArrowUp');
  assert.equal(await state(), 'full', 'arrow up beyond the edge');
  await p.keyboard.press('ArrowLeft'); assert.equal(await state(), 'full');
  await p.keyboard.press('ArrowDown'); assert.equal(await state(), 'float');
  assert.deepEqual(errs, []);
  console.log('E2E dock-full OK');
  await ctx.close();
})().catch((e) => { console.error(e); process.exit(1); });
