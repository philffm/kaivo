// dockSheet.js — the home page's dock (test of "the dock grows into the interface"). The dock is a bar at the bottom edge;
// a press grows a window out of it with the extension's own UI (popup.html?surface=float&host=sheet). The app brings no
// header there: the window has one title bar (name, settings, attach/detach, full size, close). Dragged by that bar the window
// leaves the dock and floats where it is put (its edges and corners resize it); dropped on the dock it goes back; dragged to the
// left or right edge it becomes a column on that side, the page makes room, and the dock goes with it: the app's own dock then takes the page's place.
// Pushed against the top edge it takes its full size.
// createDockSheet({ host, titles(), getMode(), saveMode(mode), getPosition(), savePosition({ x, y }), onChange(isOpen, screen) })
// → { toggle, open, close, isOpen }
// host: the element that becomes the window; it holds the bar of tabs (.dsheet-nav with buttons carrying data-screen).
import { T } from './feedI18n.js';
import { bp } from './breakpoints.js';

const PLAIN = ['feeds', 'history', 'notes'];   // screens the running app switches to by itself, without loading again
const EDGE = 8, STEP = 24, FLOAT_W = 440, FLOAT_H = 660, DOCK_ROOM = 100;   // DOCK_ROOM: what the dock takes at the foot
const SIDE_PULL = 48;   // a drag released this close to the left or right edge docks the window there
const TOP_PULL = 6;     // released against the top edge: full size. Narrow, a floating window may sit right below that edge
const SIDES = ['left', 'right'];
const MIN_W = 340, MIN_H = 360;   // as small as a floating window gets
const EDGES = ['n', 'e', 's', 'w', 'ne', 'nw', 'sw', 'se'];   // se last: the corner that also takes the keyboard

export function createDockSheet({ host, startScreen = 'history', titles = () => ({}), getMode = () => 'sheet', saveMode = () => {}, getPosition = () => null, savePosition = () => {}, onChange = () => {}, doc = document }) {
  const win = doc.defaultView;
  const dock = doc.createElement('div'); dock.className = 'dsheet-dock'; dock.append(host.querySelector('.dsheet-nav'));
  let frame = null, watch = null, shown = false, screen = '', mode = '', position = null, opener = null;

  const wide = () => win.innerWidth >= bp('split');
  const wanted = () => { const m = mode || getMode(); return m === 'float' || m === 'full' || SIDES.includes(m) ? m : 'sheet'; };
  const loose = () => current() === 'float' || SIDES.includes(current());   // the page stays usable beside it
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
  const attach = control('dsheet-attach', 'arrow-up-right', T('Detach from the dock'), () => choose(loose() ? 'sheet' : 'float'));
  const full = control('dsheet-full', 'maximize', T('Full size'), () => choose(current() === 'full' ? 'sheet' : 'full'));
  const shut = control('dsheet-close', 'x', T('Close'), () => close());
  const bar = doc.createElement('div'); bar.className = 'dsheet-bar'; bar.append(handle, settings, attach, full, shut);
  host.prepend(bar);
  const scrim = doc.createElement('button');
  scrim.type = 'button'; scrim.className = 'dsheet-scrim'; scrim.hidden = true; scrim.tabIndex = -1; scrim.setAttribute('aria-label', T('Close'));
  scrim.addEventListener('click', () => close());
  const snap = doc.createElement('div'); snap.className = 'dsheet-snap'; snap.hidden = true; snap.setAttribute('aria-hidden', 'true');   // where a drag would put the window
  host.before(scrim); host.after(dock, snap);   // the dock lies above the scrim and above a floating window

  const urlFor = (s) => chrome.runtime.getURL('popup.html') + '?surface=float&host=sheet' + (s ? '&t=' + Date.now() + '#' + s : '');
  /** Presses a control of the app in the frame (same origin); false while it is not there yet. */
  function inside(selector) {
    try { const b = frame.contentDocument.querySelector(selector); if (!b) return false; b.click(); return true; } catch (_) { return false; }
  }

  // ── where the floating window is ──
  const saved = () => position || getPosition() || {};
  const between = (v, min, max) => Math.round(Math.max(Math.min(min, max), Math.min(v, max)));
  /** The size shown: the one chosen by resizing (kept as chosen, cut to what this window has room for), else the usual one. */
  const size = (p = saved()) => ({
    w: p.w ? between(p.w, MIN_W, win.innerWidth - 2 * EDGE) : Math.min(FLOAT_W, win.innerWidth - 2 * EDGE),
    h: p.h ? between(p.h, MIN_H, win.innerHeight - 2 * EDGE) : Math.min(FLOAT_H, win.innerHeight - DOCK_ROOM - EDGE),
  });
  const clamp = (p) => {
    const s = size(p);
    return { ...p, x: Math.round(Math.max(EDGE, Math.min(p.x, win.innerWidth - s.w - EDGE))), y: Math.round(Math.max(EDGE, Math.min(p.y, win.innerHeight - s.h - EDGE))) };
  };
  const place = () => {
    const from = saved(), p = clamp(from.x === undefined ? { ...from, x: win.innerWidth, y: win.innerHeight - size(from).h - DOCK_ROOM } : from);   // first time: on the right
    const s = size(p);
    position = p;
    for (const [k, v] of [['--dsheet-x', p.x], ['--dsheet-y', p.y], ['--dsheet-float-w', s.w], ['--dsheet-float-h', s.h]]) host.style.setProperty(k, v + 'px');
  };

  /** The window's name and the pressed tab follow the screen the app shows; beside the page the app shows its own dock. */
  function follow() {
    try {
      const body = frame.contentDocument.body, own = String(shown && SIDES.includes(current())), s = body.dataset.screen;
      if (body.dataset.ownDock !== own) body.dataset.ownDock = own;
      if (s && s !== base()) screen = s;
    } catch (_) { /* no frame yet */ }
    handle.textContent = titles()[base()] || 'Kaivou';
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
    const away = shown && loose();
    scrim.hidden = !shown || away;
    bar.hidden = !shown;
    dock.hidden = SIDES.includes(state);
    for (const s of SIDES) doc.documentElement.classList.toggle('dsheet-' + s, state === s);   // the page makes room
    relabel(attach, away ? T('Attach to the dock') : T('Detach from the dock'), away ? 'arrow-down-left' : 'arrow-up-right');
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
  const escape = () => { if (shown && !loose()) close(); };   // a detached or side window stays where it was put
  const toggle = (s) => { if (shown && (!s || s === base())) close(); else open(s); };

  // ── moving it: by the title bar (not by its buttons), or with the arrow keys on the title ──
  /** Where a drag released at this point puts the window: a side, full size, back on the dock, or floating there. */
  const target = (x, y) => {
    if (x <= SIDE_PULL) return 'left';
    if (x >= win.innerWidth - SIDE_PULL) return 'right';
    if (y <= TOP_PULL) return 'full';
    return y > win.innerHeight - DOCK_ROOM && Math.abs(x - win.innerWidth / 2) < 200 ? 'sheet' : 'float';
  };
  const preview = (where) => { snap.hidden = !where || where === 'float'; snap.dataset.where = where || ''; };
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
      position = clamp({ ...saved(), x: ev.clientX - grab.x, y: ev.clientY - grab.y });
      if (current() !== 'float') choose('float'); else place();
      preview(target(ev.clientX, ev.clientY));
    };
    const up = (ev) => {
      bar.removeEventListener('pointermove', move); bar.removeEventListener('pointerup', up); bar.removeEventListener('pointercancel', up);
      host.classList.remove('dsheet-dragging');
      preview('');
      if (!grab) return;
      const where = ev.type === 'pointerup' ? target(ev.clientX, ev.clientY) : 'float';
      if (where === 'float') savePosition(position); else choose(where);
    };
    if (bar.setPointerCapture) bar.setPointerCapture(e.pointerId);   // the frame must not swallow the drag
    bar.addEventListener('pointermove', move); bar.addEventListener('pointerup', up); bar.addEventListener('pointercancel', up);
  });
  handle.addEventListener('keydown', (e) => {
    const d = { ArrowLeft: [-STEP, 0], ArrowRight: [STEP, 0], ArrowUp: [0, -STEP], ArrowDown: [0, STEP] }[e.key];
    if (!d || !wide()) return;
    e.preventDefault();
    const now = current();
    if (SIDES.includes(now) && (e.key === 'ArrowLeft') === (now === 'left') && d[0]) return;   // already at that edge
    if (now === 'full' && e.key !== 'ArrowDown') return;   // only down leads out of full size
    const rect = now === 'float' ? position : { x: host.getBoundingClientRect().left, y: host.getBoundingClientRect().top };
    // pushed on against an edge it already touches: it becomes that side's column
    if (now === 'float' && d[0] && clamp({ ...saved(), x: rect.x + d[0], y: rect.y }).x === rect.x) { choose(d[0] < 0 ? 'left' : 'right'); return; }
    if (now === 'float' && d[1] < 0 && clamp({ ...saved(), x: rect.x, y: rect.y + d[1] }).y === rect.y) { choose('full'); return; }
    position = clamp({ ...saved(), x: rect.x + d[0], y: rect.y + d[1] });
    if (now !== 'float') choose('float'); else place();
    savePosition(position);
  });

  // ── resizing the floating window: by any edge or corner, or with the arrow keys on the lower right corner ──
  /** The place and size after the named edges moved by dx, dy; the opposite edges stay where they are. */
  const resized = (r, edge, dx, dy) => {
    const out = { ...r }, right = r.x + r.w, bottom = r.y + r.h;
    if (edge.includes('e')) out.w = between(r.w + dx, MIN_W, win.innerWidth - EDGE - r.x);
    if (edge.includes('w')) { out.w = between(r.w - dx, MIN_W, right - EDGE); out.x = right - out.w; }
    if (edge.includes('s')) out.h = between(r.h + dy, MIN_H, win.innerHeight - EDGE - r.y);
    if (edge.includes('n')) { out.h = between(r.h - dy, MIN_H, bottom - EDGE); out.y = bottom - out.h; }
    return out;
  };
  const shape = () => ({ x: position.x, y: position.y, ...size() });
  for (const edge of EDGES) {
    const corner = edge === 'se', grip = doc.createElement(corner ? 'button' : 'div');
    grip.className = 'dsheet-grip'; grip.dataset.edge = edge;
    if (corner) { grip.type = 'button'; grip.title = T('Resize the window'); grip.setAttribute('aria-label', grip.title); } else grip.setAttribute('aria-hidden', 'true');
    grip.addEventListener('pointerdown', (e) => {
      if (current() !== 'float' || e.button !== 0) return;
      e.preventDefault();
      const from = { x: e.clientX, y: e.clientY }, start = shape();
      host.classList.add('dsheet-dragging');   // no easing, and the frame does not swallow the drag
      const move = (ev) => { position = resized(start, edge, ev.clientX - from.x, ev.clientY - from.y); place(); };
      const up = () => {
        grip.removeEventListener('pointermove', move); grip.removeEventListener('pointerup', up); grip.removeEventListener('pointercancel', up);
        host.classList.remove('dsheet-dragging');
        savePosition(position);
      };
      if (grip.setPointerCapture) grip.setPointerCapture(e.pointerId);
      grip.addEventListener('pointermove', move); grip.addEventListener('pointerup', up); grip.addEventListener('pointercancel', up);
    });
    if (corner) grip.addEventListener('keydown', (e) => {
      const d = { ArrowLeft: [-STEP, 0], ArrowRight: [STEP, 0], ArrowUp: [0, -STEP], ArrowDown: [0, STEP] }[e.key];
      if (!d || current() !== 'float') return;
      e.preventDefault();
      // where the window's own edge stops this corner, growing goes the other way
      const start = shape(), grown = resized(start, 'se', d[0], d[1]);
      position = grown.w === start.w && grown.h === start.h && (d[0] > 0 || d[1] > 0) ? resized(start, 'nw', -d[0], -d[1]) : grown;
      place(); savePosition(position);
    });
    host.append(grip);
  }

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
