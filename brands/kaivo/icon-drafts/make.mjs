// Draft iOS icons for Kaivo. Writes layer SVGs, flat 1024 PNGs and a comparison sheet next to this file.
// Run: PLAYWRIGHT=<path to playwright> node make.mjs
import fs from 'node:fs'; import path from 'node:path'; import { createRequire } from 'node:module';
const dir = path.dirname(new URL(import.meta.url).pathname);
const { chromium } = createRequire(import.meta.url)(process.env.PLAYWRIGHT);
const C = { deep: '#0B525E', main: '#0F6675', mid: '#1C7F8E', light: '#3FA6B3', pale: '#7CCBD4', foam: '#E8F6F7', night: '#111D20', white: '#ffffff' };
const svg = body => `<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">${body}</svg>\n`;
const grad = (id, stops, extra = 'x1="0" y1="0" x2="0" y2="1"', tag = 'linearGradient') => `<defs><${tag} id="${id}" ${extra}>${stops.map(([o, c]) => `<stop offset="${o}" stop-color="${c}"/>`).join('')}</${tag}></defs>`;
const full = (id, fill = `url(#${id})`) => `<rect width="1024" height="1024" fill="${fill}"/>`;
// a water band: wave edge on top, filled down to the bottom
const band = (y, amp, shift, fill, op = 1) => { let d = `M${-512 + shift} ${y}`; for (let i = 0; i < 6; i++) d += ` q128 ${-amp} 256 0 t256 0`; return `<path d="${d} V1100 H${-512 + shift} Z" fill="${fill}" fill-opacity="${op}"/>`; };
const line = (d, color, w, op = 1) => `<path d="${d}" fill="none" stroke="${color}" stroke-width="${w}" stroke-opacity="${op}" stroke-linecap="round" stroke-linejoin="round"/>`;

// the existing mark's book, as two solid pages (reads better small than the outline)
const pageL = 'M492 300C412 246 318 228 214 238Q192 241 192 264V574Q192 598 216 596C318 586 412 604 492 660Z';
const pageR = 'M532 300C612 246 706 228 810 238Q832 241 832 264V574Q832 598 808 596C706 586 612 604 532 660Z';
const book = fill => `<path d="${pageL}" fill="${fill}"/><path d="${pageR}" fill="${fill}"/>`;

const drafts = [
  { id: '1-tiefes-wasser', name: '1 · Tiefes Wasser', note: 'Buch über Wasserschichten, nach unten dunkler',
    layers: (m) => ({
      background: grad('bg', m.bg1) + full('bg'),
      water: band(690, 70, 0, m.w1, .55) + band(790, 70, 150, m.w2, .85) + band(890, 60, 40, m.w3),
      book: `<g transform="translate(0 -52)">${book(m.fg)}</g>`,
    }),
    light: { bg1: [[0, C.light], [.55, C.main], [1, C.deep]], w1: C.mid, w2: C.deep, w3: C.night, fg: C.white },
    dark:  { bg1: [[0, C.deep], [1, C.night]], w1: C.main, w2: C.deep, w3: C.night, fg: C.pale },
    mono:  { bg1: [[0, '#1c1c1c'], [1, '#000']], w1: '#555', w2: '#333', w3: '#1a1a1a', fg: '#eee' } },
  { id: '2-brunnen-von-oben', name: '2 · Brunnen von oben', note: 'Blick in den Brunnen, ein Tropfen, Ringe',
    layers: (m) => ({
      background: grad('bg', m.bg1) + full('bg'),
      well: [[404, m.r1], [318, m.r2], [232, m.r3]].map(([r, f]) => `<circle cx="512" cy="512" r="${r}" fill="${f}"/>`).join(''),
      ripple: `<circle cx="512" cy="512" r="150" fill="none" stroke="${m.ring}" stroke-width="34"/><circle cx="512" cy="512" r="62" fill="${m.fg}"/>` + line('M258 442A262 262 0 0 1 442 258', m.fg, 34, .9),
    }),
    light: { bg1: [[0, C.light], [1, C.main]], r1: C.deep, r2: C.main, r3: C.night, ring: C.pale, fg: C.white },
    dark:  { bg1: [[0, C.deep], [1, C.night]], r1: C.main, r2: C.deep, r3: C.night, ring: C.light, fg: C.foam },
    mono:  { bg1: [[0, '#1c1c1c'], [1, '#000']], r1: '#444', r2: '#2a2a2a', r3: '#080808', ring: '#999', fg: '#eee' } },
  { id: '3-buch-wird-wasser', name: '3 · Buch wird Wasser', note: 'Die Seiten laufen unten in Wellen aus',
    layers: (m) => {
      const wave = y => `M212 ${y}q75 -62 150 0t150 0t150 0t150 0`;
      return {
        background: grad('bg', m.bg1) + full('bg'),
        waves: line(wave(698), m.w1, 58) + line(wave(812), m.w2, 52),
        book: `<g transform="translate(0 -36)"><path d="M492 296C412 242 318 224 214 234Q192 237 192 260V612q80 -52 150 -14t150 22Z" fill="${m.fg}"/><path d="M532 296C612 242 706 224 810 234Q832 237 832 260V612q-80 -52 -150 -14t-150 22Z" fill="${m.fg}"/></g>`,
      };
    },
    light: { bg1: [[0, C.mid], [1, C.deep]], w1: C.pale, w2: C.light, fg: C.white },
    dark:  { bg1: [[0, '#111D20'], [1, '#111D20']], w1: C.light, w2: C.mid, fg: C.foam },
    mono:  { bg1: [[0, '#1c1c1c'], [1, '#000']], w1: '#999', w2: '#666', fg: '#eee' } },
];

const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 1024, height: 1024 } });
const uri = s => 'data:image/svg+xml;base64,' + Buffer.from(s).toString('base64');
const rows = [];
const now = fs.readFileSync(path.resolve(dir, '../../../mobile/ios/App/Assets.xcassets/AppIcon.appiconset/icon-1024.png'));
const nowUri = 'data:image/png;base64,' + now.toString('base64');
rows.push({ name: 'Aktuell', note: 'zum Vergleich', v: [nowUri] });
for (const d of drafts) {
  const out = path.join(dir, d.id); fs.mkdirSync(out, { recursive: true });
  const v = [];
  for (const mode of ['light', 'dark', 'mono']) {
    const layers = d.layers(d[mode]);
    const flat = svg(Object.values(layers).join(''));
    v.push(uri(flat));
    if (mode === 'light') {
      Object.entries(layers).forEach(([k, body], i) => fs.writeFileSync(path.join(out, `${i}-${k}.svg`), svg(body)));
      await page.setContent(`<style>body{margin:0}img{display:block}</style><img src="${uri(flat)}">`);
      await page.screenshot({ path: path.join(dir, `${d.id}.png`) });
    }
  }
  rows.push({ name: d.name, note: d.note, v });
}
const ic = (src, s) => `<img src="${src}" style="width:${s}px;height:${s}px;border-radius:22.4%">`;
const html = `<style>body{margin:0;width:1500px;font:16px -apple-system,sans-serif;background:#e9edef;color:#111D20}
.row{display:flex;align-items:center;gap:26px;padding:22px 30px;border-bottom:1px solid #cdd6d9}.t{width:210px}.t b{font-size:20px}.t div{margin-top:6px;opacity:.7}
.wall{display:flex;align-items:center;gap:18px;padding:18px;border-radius:22px;width:390px;height:150px}.l{background:linear-gradient(135deg,#f6d8c4,#bcd3f2)}.d{background:linear-gradient(135deg,#101218,#2a2338)}
.alt{display:flex;flex-direction:column;align-items:center;gap:6px;font-size:13px}</style>
${rows.map(r => `<div class="row"><div class="t"><b>${r.name}</b><div>${r.note}</div></div>${ic(r.v[0], 260)}
<div class="wall l">${[120, 87, 58].map(s => ic(r.v[0], s)).join('')}</div><div class="wall d">${[120, 87, 58].map(s => ic(r.v[1] || r.v[0], s)).join('')}</div>
${r.v[2] ? `<div class="alt">${ic(r.v[1], 80)}dunkel</div><div class="alt">${ic(r.v[2], 80)}getönt</div>` : ''}</div>`).join('')}`;
await page.setViewportSize({ width: 1500, height: 800 });
await page.setContent(html);
await page.screenshot({ path: path.join(dir, 'vergleich.png'), fullPage: true });
await browser.close();
