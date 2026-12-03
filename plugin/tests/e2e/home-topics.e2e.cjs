// Home page topic bubbles in Chromium (dev build): a click opens History narrowed to that topic, shown as a removable tag in the search
// field; dragging one bubble onto another offers "both" / "either" with the counts History then lists.
// Usage: node plugin/tests/e2e/home-topics.e2e.cjs plugin/dev/aish-extension-chrome [shotDir]
const { chromium } = require(process.env.PLAYWRIGHT || '/opt/npm-tools/node_modules/playwright');
const path = require('path'), fs = require('fs'), os = require('os'), assert = require('assert');
const TAGS = [['sleep', 'memory'], ['sleep', 'memory'], ['sleep', 'health'], ['sleep'], ['memory'], ['health'], ['climate', 'energy'], ['climate', 'energy']];
(async () => {
  const ext = path.resolve(process.argv[2] || 'plugin/dev/aish-extension-chrome'), shots = process.argv[3];
  const ctx = await chromium.launchPersistentContext(fs.mkdtempSync(path.join(os.tmpdir(), 'pw-hot-')), { headless: false, args: ['--headless=new', `--disable-extensions-except=${ext}`, `--load-extension=${ext}`, '--no-sandbox'], viewport: { width: 1280, height: 860 } });
  let sw = ctx.serviceWorkers()[0]; if (!sw) sw = await ctx.waitForEvent('serviceworker');
  const id = new URL(sw.url()).host;
  await sw.evaluate(async (TAGS) => {
    const now = Date.now();
    const arts = TAGS.map((tags, i) => ({ id: 'a' + i, title: 'Article ' + i, url: 'https://example.com/' + i, summary: '<p>Summary</p>', tags, timestamp: new Date(now - i * 864e5).toISOString() }));
    await chrome.storage.local.set({ 'articles:index': arts });
    for (const a of arts) await chrome.storage.local.set({ ['article:' + a.id]: a });
    await chrome.storage.sync.set({ onboardingComplete: true, onboardingDone: true });
  }, TAGS);
  const p = await ctx.newPage(); const errs = []; p.on('pageerror', (e) => errs.push(e.message));
  await p.goto(`chrome-extension://${id}/home.html`);
  await p.waitForSelector('.hm-bubble', { timeout: 10000 });
  await p.waitForTimeout(1500);
  const shot = async (n) => { if (shots) await p.screenshot({ path: path.join(shots, n + '.png') }); };
  const centre = (name) => p.evaluate((name) => { const g = [...document.querySelectorAll('.hm-bubble')].find((x) => x.querySelector('title').textContent.toLowerCase().startsWith(name)); g.scrollIntoView({ block: 'center' }); const r = g.querySelector('circle').getBoundingClientRect(); return { x: r.x + r.width / 2, y: r.y + r.height / 2 }; }, name);
  const drag = async (from, to) => { await centre(from); const b = await centre(to), a = await centre(from); await p.mouse.move(a.x, a.y); await p.mouse.down(); await p.mouse.move(b.x, b.y, { steps: 12 }); await shot('drag'); await p.mouse.up(); };
  const history = async () => { await p.waitForSelector('iframe.dsheet-frame', { timeout: 5000 }); await p.waitForTimeout(2500); const f = p.frames().find((x) => x.url().includes('popup.html')); return f; };
  const listed = (f) => f.evaluate(() => ({ tags: [...document.querySelectorAll('#searchInputWrap .search-tag-text')].map((x) => x.textContent.toLowerCase()), join: document.querySelector('.search-tag-join')?.textContent, cards: [...document.querySelectorAll('#articleList .article-card')].filter((c) => c.style.display !== 'none').length }));

  await drag('sleep', 'memory');
  await p.waitForSelector('.card-menu');
  const items = await p.evaluate(() => [...document.querySelectorAll('.card-menu-item')].map((b) => [...b.querySelectorAll('.card-menu-tx, .card-menu-tag')].map((x) => x.textContent.trim()).join('')));
  await shot('choice');
  const dockAfterDrag = await p.locator('iframe.dsheet-frame').count();
  assert.equal(dockAfterDrag, 0, 'a drag opens no screen by itself');
  await p.click('.card-menu-item >> nth=0');
  let f = await history();
  const both = await listed(f);
  await shot('history-both');
  await f.click('.search-tag-join'); await p.waitForTimeout(700);
  const either = await listed(f);
  await f.click('.search-tag-x >> nth=0'); await p.waitForTimeout(700);
  const one = await listed(f);
  await shot('history-one');
  await f.click('.search-tag-x >> nth=0'); await p.waitForTimeout(700);
  const none = await listed(f);

  await p.goto(`chrome-extension://${id}/home.html`); await p.waitForSelector('.hm-bubble'); await p.waitForTimeout(1500);
  await drag('sleep', 'climate'); await p.waitForSelector('.card-menu');
  const disjoint = await p.evaluate(() => [...document.querySelectorAll('.card-menu-item')].map((b) => [...b.querySelectorAll('.card-menu-tx, .card-menu-tag')].map((x) => x.textContent.trim()).join('')));
  await p.keyboard.press('Escape'); await p.waitForTimeout(600);
  const back = await p.evaluate(() => [...document.querySelectorAll('.hm-bubble')].every((g) => !g.style.transform && !g.classList.contains('is-dragging') && !g.classList.contains('is-target')));
  // released on empty space: nothing opens (not the graph either)
  const from = await centre('climate'); await p.mouse.move(from.x, from.y); await p.mouse.down(); await p.mouse.move(from.x, from.y - 75, { steps: 8 }); await shot('held'); await p.mouse.up(); await p.waitForTimeout(900);
  assert.equal(await p.locator('iframe.dsheet-frame').count(), 0, 'a drop on nothing opens nothing');
  assert.equal(await p.locator('.card-menu').count(), 0);
  // keyboard: Shift+Enter picks one up, Enter on another offers the choice
  const bubble = (n) => p.locator('.hm-bubble', { has: p.locator('title', { hasText: new RegExp('^' + n, 'i') }) });
  await bubble('sleep').focus(); await p.keyboard.press('Shift+Enter'); await bubble('memory').focus(); await p.keyboard.press('Enter');
  await p.waitForSelector('.card-menu'); await p.keyboard.press('Escape'); await p.waitForTimeout(400);
  assert.equal(await p.locator('iframe.dsheet-frame').count(), 0, 'picking by keyboard opens only the choice');
  const s = await centre('sleep'); await p.mouse.click(s.x, s.y);
  f = await history();
  const click = await listed(f);
  console.log(JSON.stringify({ items, both, either, one, none, disjoint, back, click, errs }, null, 1));
  assert.deepEqual(items, ['Both topics2', 'Either topic5']);
  assert.deepEqual([both.tags, both.cards], [['sleep', 'memory'], 2]);
  assert.deepEqual([either.join, either.cards], ['or', 5]);
  assert.deepEqual([one.tags, one.cards], [['memory'], 3]);
  assert.deepEqual([none.tags, none.cards], [[], 8]);
  assert.deepEqual(disjoint, ['Either topic6'], 'no shared article: only "either"');
  assert(back, 'the bubble goes back');
  assert.deepEqual([click.tags, click.cards], [['sleep'], 4]);
  assert.deepEqual(errs, []);
  await ctx.close(); console.log('E2E home-topics OK');
})().catch((e) => { console.error(e); process.exit(1); });
