// The look before the first paint: applying the appearance keeps a copy, and themeBoot.js (in <head>) puts it on <html> at once.
import { setup, imp } from './harness.mjs'; import assert from 'assert'; import fs from 'fs'; import vm from 'vm';
const { w } = setup({});
const d = w.document, root = d.documentElement, kept = {};
const store = { getItem: (k) => kept[k] ?? null, setItem: (k, v) => { kept[k] = String(v); } };
Object.defineProperty(globalThis, 'localStorage', { configurable: true, value: store });
Object.defineProperty(globalThis, 'location', { configurable: true, value: { protocol: 'chrome-extension:' } });
const { applyA11y } = await imp('../src/modules/a11y.js');
const boot = fs.readFileSync(new URL('../src/themeBoot.js', import.meta.url), 'utf8');
const bare = () => { for (const a of [...root.attributes]) if (a.name.startsWith('data-')) root.removeAttribute(a.name); root.style.removeProperty('--text-scale'); };
const run = () => vm.runInNewContext(boot, { localStorage: store, document: d, JSON });

bare(); run(); assert(!root.hasAttribute('data-theme'), 'nothing kept yet: the defaults, as before');
applyA11y({ theme: 'dark', design: 'postil', colorScheme: 'viola', textScale: 120, fontStyle: 'sans', iconStyle: 'icons', reduceMotion: true });
const look = () => Object.fromEntries([...root.attributes].filter((a) => a.name.startsWith('data-')).map((a) => [a.name, a.value]));
const want = look(), scale = root.style.getPropertyValue('--text-scale');
assert(want['data-theme'] === 'dark' && scale === '1.2', JSON.stringify(want));
bare(); run();
assert.deepEqual(look(), want, 'the next opening has it before any module runs'); assert.equal(root.style.getPropertyValue('--text-scale'), scale);

// the popup does not read the home page's font choice: it stays in the copy
applyA11y({ theme: 'light' }); bare(); run();
assert(root.getAttribute('data-theme') === 'light' && root.getAttribute('data-fontstyle') === 'sans' && !root.hasAttribute('data-motion'), JSON.stringify(look()));
applyA11y({ theme: '', fontStyle: '' }); bare(); run();
assert(!root.hasAttribute('data-theme') && !root.hasAttribute('data-fontstyle'), 'follow the system again, serif again');

// not on web pages, and nothing odd gets onto the page
const before = kept['aish:look'];
globalThis.location.protocol = 'https:'; applyA11y({ theme: 'dark' }); assert.equal(kept['aish:look'], before, 'a web page keeps no copy');
kept['aish:look'] = JSON.stringify({ attrs: { 'data-theme': 'x" onload="y', onclick: 'z' }, scale: '9; color: red' }); bare(); run();
assert(!root.hasAttribute('data-theme') && !root.hasAttribute('onclick') && !root.style.getPropertyValue('--text-scale'));
kept['aish:look'] = '{broken'; run();

// every page loads it in <head>, before the style sheet
for (const page of ['popup.html', 'home.html', 'readerPage.html']) {
  const html = fs.readFileSync(new URL('../src/' + page, import.meta.url), 'utf8');
  const at = html.indexOf('<script src="themeBoot.js"></script>');
  assert(at > 0 && at < html.indexOf('href="styles.css"') && at < html.indexOf('</head>'), page);
}
console.log('TEST 306 OK'); process.exit(0);
