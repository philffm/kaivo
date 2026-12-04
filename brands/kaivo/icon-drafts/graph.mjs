// Variants of draft 3 ("book becomes water"), some with a knowledge graph. Run: PLAYWRIGHT=<path> node graph.mjs
import fs from 'node:fs'; import path from 'node:path'; import { createRequire } from 'node:module';
const dir = path.dirname(new URL(import.meta.url).pathname);
const { chromium } = createRequire(import.meta.url)(process.env.PLAYWRIGHT);
const light = { bg: ['#1C7F8E', '#0B525E'], w1: '#7CCBD4', w2: '#3FA6B3', fg: '#ffffff' };
const dark = { bg: ['#0F6675', '#111D20'], w1: '#7CCBD4', w2: '#3FA6B3', fg: '#E8F6F7' };
const svg = body => `<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">${body}</svg>\n`;
const bg = m => `<defs><linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${m.bg[0]}"/><stop offset="1" stop-color="${m.bg[1]}"/></linearGradient></defs><rect width="1024" height="1024" fill="url(#bg)"/>`;
const line = (d, c, w) => `<path d="${d}" fill="none" stroke="${c}" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round"/>`;
const dot = ([x, y], r, c) => `<circle cx="${x}" cy="${y}" r="${r}" fill="${c}"/>`;
const wave = y => `M212 ${y}q75 -62 150 0t150 0t150 0t150 0`;
const book = (m, t = 'translate(0 -36)') => `<g transform="${t}"><path d="M492 296C412 242 318 224 214 234Q192 237 192 260V612q80 -52 150 -14t150 22Z" fill="${m.fg}"/><path d="M532 296C612 242 706 224 810 234Q832 237 832 260V612q-80 -52 -150 -14t-150 22Z" fill="${m.fg}"/></g>`;
const net = (pts, edges, c, w, r) => edges.map(([a, b]) => line(`M${pts[a]}L${pts[b]}`, c, w)).join('') + pts.map((p, i) => dot(p, Array.isArray(r) ? r[i] : r, c)).join('');
const variants = [
  { id: '3a-pur', name: '3a · Pur', note: 'wie gehabt, Dunkelmodus aufgehellt',
    layers: m => ({ background: bg(m), waves: line(wave(698), m.w1, 58) + line(wave(812), m.w2, 52), book: book(m) }) },
  { id: '3b-netz-im-wasser', name: '3b · Netz im Wasser', note: 'die zweite Welle wird zum Wissensnetz',
    layers: m => { const p = [[232, 862], [372, 778], [512, 862], [652, 778], [792, 862]];
      return { background: bg(m), wave: line(wave(690), m.w1, 56), graph: net(p, [[0, 1], [1, 2], [2, 3], [3, 4]], m.w2, 26, 40), book: book(m, 'translate(0 -44)') }; } },
  { id: '3c-netz-steigt-auf', name: '3c · Netz steigt auf', note: 'Themen steigen aus dem Buch',
    layers: m => { const p = [[322, 232], [512, 150], [702, 232]];
      return { background: bg(m), waves: line(wave(784), m.w1, 54) + line(wave(882), m.w2, 48), graph: net(p, [[0, 1], [1, 2]], m.w1, 24, [42, 54, 42]) + line('M512 150V350', m.w1, 24), book: book(m, 'translate(102 150) scale(.8)') }; } },
  { id: '3d-netz-auf-den-seiten', name: '3d · Netz auf den Seiten', note: 'Graph steht ausgespart im Buch',
    layers: m => { const p = [[286, 372], [402, 480], [622, 358], [738, 470], [296, 508]];
      return { background: bg(m), waves: line(wave(698), m.w1, 58) + line(wave(812), m.w2, 52), book: book(m), graph: net(p, [[0, 1], [4, 1], [2, 3]], m.bg[0], 20, 32) + line('M402 480C470 420 548 380 622 358', m.bg[0], 20) }; } },
];
const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 1024, height: 1024 } });
const uri = s => 'data:image/svg+xml;base64,' + Buffer.from(s).toString('base64');
const rows = [];
for (const v of variants) {
  const out = path.join(dir, v.id); fs.mkdirSync(out, { recursive: true });
  const L = v.layers(light), flat = svg(Object.values(L).join(''));
  Object.entries(L).forEach(([k, body], i) => fs.writeFileSync(path.join(out, `${i}-${k}.svg`), svg(body)));
  await page.setContent(`<style>body{margin:0}img{display:block}</style><img src="${uri(flat)}">`);
  await page.screenshot({ path: path.join(dir, `${v.id}.png`) });
  rows.push({ ...v, l: uri(flat), d: uri(svg(Object.values(v.layers(dark)).join(''))) });
}
const ic = (src, s) => `<img src="${src}" style="width:${s}px;height:${s}px;border-radius:22.4%">`;
await page.setViewportSize({ width: 1270, height: 800 });
await page.setContent(`<style>body{margin:0;width:1270px;font:16px -apple-system,sans-serif;background:#e9edef;color:#111D20}
.row{display:flex;align-items:center;gap:26px;padding:22px 30px;border-bottom:1px solid #cdd6d9}.t{width:200px}.t b{font-size:20px}.t div{margin-top:6px;opacity:.7}
.wall{display:flex;align-items:center;gap:18px;padding:18px;border-radius:22px;width:340px;height:150px}.l{background:linear-gradient(135deg,#f6d8c4,#bcd3f2)}.d{background:linear-gradient(135deg,#101218,#2a2338)}</style>
${rows.map(r => `<div class="row"><div class="t"><b>${r.name}</b><div>${r.note}</div></div>${ic(r.l, 260)}<div class="wall l">${[120, 60, 40].map(s => ic(r.l, s)).join('')}</div><div class="wall d">${[120, 60, 40].map(s => ic(r.d, s)).join('')}</div></div>`).join('')}`);
await page.screenshot({ path: path.join(dir, 'vergleich-3.png'), fullPage: true });
await browser.close();
