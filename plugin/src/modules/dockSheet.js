// dockSheet.js — the home page's dock (test of "the dock grows into the interface"): closed it is a small bar at the bottom edge,
// open it grows into a sheet with the extension's own UI (popup.html?surface=float). The sheet can be kept small in the corner
// (the page stays usable) or made full size; the app inside brings its own bottom dock and Close button.
// createDockSheet({ host, getMode(), saveMode(mode), onChange(isOpen, screen) }) → { toggle, open, close, isOpen }
// host: the element holding the closed bar (.dsheet-nav with buttons carrying data-screen).
import { T } from './feedI18n.js';
import { bp } from './breakpoints.js';

const PLAIN = ['feeds', 'history', 'notes'];   // screens the running app switches to by itself, without loading again

export function createDockSheet({ host, startScreen = 'history', getMode = () => 'sheet', saveMode = () => {}, onChange = () => {}, doc = document }) {
  const win = doc.defaultView;
  const nav = host.querySelector('.dsheet-nav');
  let frame = null, shown = false, screen = '', mode = '', opener = null;

  const wide = () => win.innerWidth >= bp('split');
  const wanted = () => { const m = mode || getMode(); return m === 'pin' || m === 'full' ? m : 'sheet'; };
  const current = () => (wide() ? wanted() : 'sheet');   // a narrow window has one form: the sheet over the whole width

  // line icons like the rest of the home page's bar and header (not the app's emoji look, where "full size" is a tiny arrow)
  const glyph = (name) => {
    const svg = doc.createElementNS('http://www.w3.org/2000/svg', 'svg'), use = doc.createElementNS('http://www.w3.org/2000/svg', 'use');
    svg.setAttribute('class', 'icon icon--sm'); svg.setAttribute('aria-hidden', 'true'); svg.setAttribute('focusable', 'false');
    use.setAttribute('href', '#i-' + name); svg.append(use); return svg;
  };
  const control = (cls, icon, label, run) => {
    const b = doc.createElement('button');
    b.type = 'button'; b.className = 'dsheet-ctl ' + cls; b.title = label; b.setAttribute('aria-label', label); b.setAttribute('aria-pressed', 'false');
    b.append(glyph(icon)); b.addEventListener('click', run);
    return b;
  };
  const choose = (m) => { mode = current() === m ? 'sheet' : m; saveMode(mode === 'full' ? 'sheet' : mode); render(); };   // full size is for now only
  const pin = control('dsheet-pin', 'pin', T('Keep it small in the corner'), () => choose('pin'));
  const full = control('dsheet-full', 'maximize', T('Full size'), () => choose('full'));
  const bar = doc.createElement('div'); bar.className = 'dsheet-bar'; bar.hidden = true; bar.append(pin, full);
  host.prepend(bar);
  const scrim = doc.createElement('button');
  scrim.type = 'button'; scrim.className = 'dsheet-scrim'; scrim.hidden = true; scrim.tabIndex = -1; scrim.setAttribute('aria-label', T('Close'));
  scrim.addEventListener('click', () => close());
  host.before(scrim);

  const urlFor = (s) => chrome.runtime.getURL('popup.html') + '?surface=float' + (s ? '&t=' + Date.now() + '#' + s : '');
  const switchInside = (s) => {
    try { const b = frame.contentDocument.querySelector('#bottomNav .nav-item[data-screen="' + s + '"]'); if (!b) return false; b.click(); return true; } catch (_) { return false; }
  };

  function render() {
    host.dataset.state = shown ? current() : 'closed';
    scrim.hidden = !shown || current() === 'pin';
    bar.hidden = !shown; nav.hidden = shown;
    pin.setAttribute('aria-pressed', String(current() === 'pin'));
    full.setAttribute('aria-pressed', String(current() === 'full'));
    if (frame) frame.inert = !shown;
    onChange(shown, shown ? screen : '');
  }
  /** Shows the app, optionally on one screen ('feeds', 'history', 'notes', 'settings', or a deeper link such as 'history/graph'). */
  function open(next) {
    const was = shown;
    if (!frame) {
      screen = next || startScreen;
      frame = doc.createElement('iframe'); frame.className = 'dsheet-frame'; frame.title = T('Open app'); frame.src = urlFor(screen);
      bar.after(frame);
    } else if (next) {
      if (!(PLAIN.includes(next) && switchInside(next))) frame.src = urlFor(next);
      screen = next;
    }
    if (!was) opener = doc.activeElement;
    shown = true; render();
    if (!was) frame.focus();
  }
  /** Back to the bar. The app stays loaded (a reading aloud goes on, the next opening is instant). */
  function close() {
    if (!shown) return;
    const inside = host.contains(doc.activeElement) || doc.activeElement === scrim;
    shown = false; render();
    if (inside && opener && opener.isConnected) opener.focus();
  }
  const escape = () => { if (shown && current() !== 'pin') close(); };   // a sheet kept in the corner stays
  const toggle = (s) => { if (shown && (!s || s === screen)) close(); else open(s); };

  win.addEventListener('resize', () => { if (shown) render(); });
  win.addEventListener('message', (e) => {
    if (!frame || e.source !== frame.contentWindow || e.origin !== win.location.origin || !e.data) return;
    if (e.data.aishFloat === 'close') close();
    else if (e.data.aishFloat === 'escape') escape();   // Esc pressed inside the app, which had no use for it
  });
  doc.addEventListener('keydown', (e) => { if (e.key === 'Escape' && !e.defaultPrevented) escape(); });
  host.dataset.state = 'closed';
  return { toggle, open, close, isOpen: () => shown };
}
