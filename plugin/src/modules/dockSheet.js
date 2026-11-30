// dockSheet.js — the home page's dock (test of "the dock grows into the interface"). The dock, a bar at the bottom edge, is
// always there; a press grows a window out of it with the extension's own UI (popup.html?surface=float&host=sheet). The app
// brings neither header nor dock there: the window has one title bar (name, settings, attach/detach, full size, close) and
// the page's dock switches its screens. Dragged by the title bar the window leaves the dock and floats where it is put;
// dropped on the dock it goes back.
// createDockSheet({ host, titles(), getMode(), saveMode(mode), getPosition(), savePosition({ x, y }), onChange(isOpen, screen) })
// → { toggle, open, close, isOpen }
// host: the element that becomes the window; it holds the bar of tabs (.dsheet-nav with buttons carrying data-screen).
import { T } from './feedI18n.js';
import { bp } from './breakpoints.js';

const PLAIN = ['feeds', 'history', 'notes'];   // screens the running app switches to by itself, without loading again
const EDGE = 8, STEP = 24, FLOAT_W = 440, FLOAT_H = 660, DOCK_ROOM = 100;   // DOCK_ROOM: what the dock takes at the foot

export function createDockSheet({ host, startScreen = 'history', titles = () => ({}), getMode = () => 'sheet', saveMode = () => {}, getPosition = () => null, savePosition = () => {}, onChange = () => {}, doc = document }) {
  const win = doc.defaultView;
  const dock = doc.createElement('div'); dock.className = 'dsheet-dock'; dock.append(host.querySelector('.dsheet-nav'));
  let frame = null, watch = null, shown = false, screen = '', mode = '', position = null, opener = null;

  const wide = () => win.innerWidth >= bp('split');
  const wanted = () => { const m = mode || getMode(); return m === 'float' || m === 'full' ? m : 'sheet'; };
  const current = () => (wide() ? wanted() : 'sheet');   // a narrow window has one form: the sheet over the dock
  const base = () => screen.split('/')[0].split('=')[0];

  // line icons like the rest of the home page (not the app's emoji look)
  const glyph = (name) => {
    const svg = doc.createElementNS('http://www.w3.org/2000/svg', 'svg'), use = doc.createElementNS('http://www.w3.org/2000/svg', 'use');
    svg.setAttribute('class', 'icon icon--sm'); svg.setAttribute('aria-hidden', 'true'); svg.setAttribute('focusable', 'false');
    use.setAttribute('href', '#i-' + name); svg.append(use); return svg;
  };
  const control = (cls, icon, label, run) => {
    const b = doc.createElement('button');
    b.type = 'button'; b.className = 'dsheet-ctl ' + cls; b.title = label; b.setAttribute('aria-label', label);
    b.append(glyph(icon)); b.addEventListener('click', run);
    return b;
  };
  const relabel = (b, label, icon) => { b.title = label; b.setAttribute('aria-label', label); b.replaceChildren(glyph(icon)); };

  const handle = doc.createElement('button');
  handle.type = 'button'; handle.className = 'dsheet-handle'; handle.title = T('Move the window');
  const settings = control('dsheet-settings', 'settings', T('Settings'), () => { if (!inside('#settingsButton')) open('settings'); });
  const attach = control('dsheet-attach', 'arrow-up-right', T('Detach from the dock'), () => choose(current() === 'float' ? 'sheet' : 'float'));
  const full = control('dsheet-full', 'maximize', T('Full size'), () => choose(current() === 'full' ? 'sheet' : 'full'));
  const shut = control('dsheet-close', 'x', T('Close'), () => close());
  const bar = doc.createElement('div'); bar.className = 'dsheet-bar'; bar.append(handle, settings, attach, full, shut);
  host.prepend(bar);
  const scrim = doc.createElement('button');
  scrim.type = 'button'; scrim.className = 'dsheet-scrim'; scrim.hidden = true; scrim.tabIndex = -1; scrim.setAttribute('aria-label', T('Close'));
  scrim.addEventListener('click', () => close());
  host.before(scrim); host.after(dock);   // the dock lies above the scrim and above a floating window

  const urlFor = (s) => chrome.runtime.getURL('popup.html') + '?surface=float&host=sheet' + (s ? '&t=' + Date.now() + '#' + s : '');
  /** Presses a control of the app in the frame (same origin); false while it is not there yet. */
  function inside(selector) {
    try { const b = frame.contentDocument.querySelector(selector); if (!b) return false; b.click(); return true; } catch (_) { return false; }
  }

  // ── where the floating window is ──
  const size = () => ({ w: Math.min(FLOAT_W, win.innerWidth - 2 * EDGE), h: Math.min(FLOAT_H, win.innerHeight - DOCK_ROOM - EDGE) });
  const clamp = (p) => {
    const s = size();
    return { x: Math.round(Math.max(EDGE, Math.min(p.x, win.innerWidth - s.w - EDGE))), y: Math.round(Math.max(EDGE, Math.min(p.y, win.innerHeight - s.h - EDGE))) };
  };
  const place = () => {
    const s = size(), p = clamp(position || getPosition() || { x: win.innerWidth, y: win.innerHeight - s.h - DOCK_ROOM });   // first time: on the right
    position = p;
    for (const [k, v] of [['--dsheet-x', p.x], ['--dsheet-y', p.y], ['--dsheet-float-w', s.w], ['--dsheet-float-h', s.h]]) host.style.setProperty(k, v + 'px');
  };

  /** The window's name and the pressed tab follow the screen the app shows. */
  function follow() {
    try { const s = frame.contentDocument.body.dataset.screen; if (s && s !== base()) screen = s; } catch (_) { /* no frame yet */ }
    handle.textContent = titles()[base()] || 'Kaivo';
    onChange(shown, shown ? base() : '');
  }
  function listen() {
    if (watch) watch.disconnect();
    try {
      watch = new win.MutationObserver(follow);
      watch.observe(frame.contentDocument.body, { attributes: true, attributeFilter: ['data-screen'] });
    } catch (_) { watch = null; }
    follow();
  }

  function render() {
    const state = shown ? current() : 'closed';
    if (state === 'float') place();
    host.dataset.state = state;
    scrim.hidden = !shown || state === 'float';
    bar.hidden = !shown;
    relabel(attach, state === 'float' ? T('Attach to the dock') : T('Detach from the dock'), state === 'float' ? 'arrow-down-left' : 'arrow-up-right');
    full.setAttribute('aria-pressed', String(state === 'full'));
    if (frame) frame.inert = !shown;
    if (shown) follow(); else onChange(false, '');
  }
  function choose(m) { mode = m; saveMode(m === 'full' ? 'sheet' : m); render(); }   // full size is for now only

  /** Shows the app, optionally on one screen ('feeds', 'history', 'notes', 'settings', or a deeper link such as 'history/graph'). */
  function open(next) {
    const was = shown;
    if (!frame) {
      screen = next || startScreen;
      frame = doc.createElement('iframe'); frame.className = 'dsheet-frame'; frame.title = T('Open app'); frame.src = urlFor(screen);
      frame.addEventListener('load', listen);
      bar.after(frame);
    } else if (next) {
      const switched = PLAIN.includes(next) && inside('#bottomNav .nav-item[data-screen="' + next + '"]');
      screen = next;
      if (!switched) frame.src = urlFor(next);
    }
    if (!was) opener = doc.activeElement;
    shown = true; render();
    if (!was) frame.focus();
  }
  /** Back into the dock. The app stays loaded (a reading aloud goes on, the next opening is instant). */
  function close() {
    if (!shown) return;
    const within = host.contains(doc.activeElement) || doc.activeElement === scrim;
    shown = false; render();
    if (within && opener && opener.isConnected) opener.focus();
  }
  const escape = () => { if (shown && current() !== 'float') close(); };   // a detached window stays where it was put
  const toggle = (s) => { if (shown && (!s || s === base())) close(); else open(s); };

  // ── moving it: by the title bar (not by its buttons), or with the arrow keys on the title ──
  bar.addEventListener('pointerdown', (e) => {
    const button = e.target.closest && e.target.closest('button');
    if (!wide() || e.button !== 0 || (button && button !== handle)) return;
    const from = { x: e.clientX, y: e.clientY }, rect = host.getBoundingClientRect();
    let grab = null;
    const move = (ev) => {
      if (!grab) {
        if (Math.abs(ev.clientX - from.x) + Math.abs(ev.clientY - from.y) < 5) return;
        // a window that leaves the dock or full size becomes small under the pointer; a floating one keeps the point held
        grab = current() === 'float' ? { x: from.x - rect.left, y: from.y - rect.top } : { x: size().w / 2, y: 18 };
        host.classList.add('dsheet-dragging');
      }
      position = clamp({ x: ev.clientX - grab.x, y: ev.clientY - grab.y });
      if (current() !== 'float') choose('float'); else place();
    };
    const up = (ev) => {
      bar.removeEventListener('pointermove', move); bar.removeEventListener('pointerup', up); bar.removeEventListener('pointercancel', up);
      host.classList.remove('dsheet-dragging');
      if (!grab) return;
      const onDock = ev.type === 'pointerup' && ev.clientY > win.innerHeight - DOCK_ROOM && Math.abs(ev.clientX - win.innerWidth / 2) < 200;
      if (onDock) choose('sheet'); else savePosition(position);
    };
    if (bar.setPointerCapture) bar.setPointerCapture(e.pointerId);   // the frame must not swallow the drag
    bar.addEventListener('pointermove', move); bar.addEventListener('pointerup', up); bar.addEventListener('pointercancel', up);
  });
  handle.addEventListener('keydown', (e) => {
    const d = { ArrowLeft: [-STEP, 0], ArrowRight: [STEP, 0], ArrowUp: [0, -STEP], ArrowDown: [0, STEP] }[e.key];
    if (!d || !wide()) return;
    e.preventDefault();
    const rect = current() === 'float' ? position : { x: host.getBoundingClientRect().left, y: host.getBoundingClientRect().top };
    position = clamp({ x: rect.x + d[0], y: rect.y + d[1] });
    if (current() !== 'float') choose('float'); else place();
    savePosition(position);
  });

  win.addEventListener('resize', () => { if (shown) render(); });
  win.addEventListener('message', (e) => {
    if (!frame || e.source !== frame.contentWindow || e.origin !== win.location.origin || !e.data) return;
    if (e.data.aishFloat === 'close') close();
    else if (e.data.aishFloat === 'escape') escape();   // Esc pressed inside the app, which had no use for it
  });
  doc.addEventListener('keydown', (e) => { if (e.key === 'Escape' && !e.defaultPrevented) escape(); });
  host.dataset.state = 'closed'; bar.hidden = true;
  return { toggle, open, close, isOpen: () => shown };
}
