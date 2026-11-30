// Home dock window: the floating window resizes by its edges and corners (and with the arrow keys on the lower right
// corner); the size is kept, cut to what the browser window has room for.
import { setup, imp } from './harness.mjs'; import assert from 'assert';
const { w } = setup({});
const d = w.document;
chrome.runtime.getURL = (x) => 'chrome-extension://kaivo/' + x;
Object.defineProperty(w, 'innerWidth', { configurable: true, value: 1500 }); Object.defineProperty(w, 'innerHeight', { configurable: true, value: 900 });
d.body.innerHTML = '<div id="hmDock" class="dsheet"><nav class="dsheet-nav"></nav></div>';
const host = d.getElementById('hmDock');
const { createDockSheet } = await imp('modules/dockSheet.js');
let kept = null;
const dock = createDockSheet({ host, doc: d, getMode: () => 'float', getPosition: () => kept, savePosition: (p) => { kept = { ...p }; } });
dock.open('history');
assert.equal(host.dataset.state, 'float');
const px = (n) => parseFloat(host.style.getPropertyValue('--dsheet-' + n));
const shape = () => [px('x'), px('y'), px('float-w'), px('float-h')];
assert.deepEqual(shape(), [1052, 140, 440, 660], 'as before: on the right, above the dock');
const grips = [...host.querySelectorAll(':scope > .dsheet-grip')];
assert.deepEqual(grips.map((g) => g.dataset.edge), ['n', 'e', 's', 'w', 'ne', 'nw', 'sw', 'se']);
const point = (el, type, x, y) => el.dispatchEvent(Object.assign(new w.Event(type, { bubbles: true, cancelable: true }), { clientX: x, clientY: y, button: 0, pointerId: 1 }));
const drag = (edge, dx, dy) => { const g = host.querySelector(`.dsheet-grip[data-edge="${edge}"]`); point(g, 'pointerdown', 700, 400); assert(host.classList.contains('dsheet-dragging')); point(g, 'pointermove', 700 + dx, 400 + dy); point(g, 'pointerup', 700 + dx, 400 + dy); assert(!host.classList.contains('dsheet-dragging')); };
drag('w', -200, 0);
assert.deepEqual(shape(), [852, 140, 640, 660], 'the left edge: wider, the right edge stays');
drag('n', 0, -100);
assert.deepEqual(shape(), [852, 40, 640, 760], 'the upper edge: taller, the lower edge stays');
drag('se', -900, -900);
assert.deepEqual(shape(), [852, 40, 340, 360], 'never smaller than the least size');
drag('e', 5000, 0);
assert.deepEqual(shape(), [852, 40, 640, 360], 'never past the browser window');
assert.deepEqual([kept.x, kept.y, kept.w, kept.h], [852, 40, 640, 360], 'kept');
const corner = host.querySelector('.dsheet-grip[data-edge="se"]');
assert(corner.tagName === 'BUTTON' && corner.getAttribute('aria-label') === 'Resize the window');
const key = (k) => corner.dispatchEvent(new w.KeyboardEvent('keydown', { key: k, bubbles: true, cancelable: true }));
key('ArrowDown'); assert.deepEqual(shape(), [852, 40, 640, 384]);
key('ArrowRight'); assert.deepEqual(shape(), [828, 40, 664, 384], 'at the right edge it grows to the left');
key('ArrowLeft'); assert.deepEqual(shape(), [828, 40, 640, 384]);
// moving keeps the size
host.querySelector('.dsheet-handle').dispatchEvent(new w.KeyboardEvent('keydown', { key: 'ArrowLeft', bubbles: true, cancelable: true }));
assert.deepEqual(shape(), [804, 40, 640, 384]); assert.equal(kept.w, 640);
// a smaller browser window cuts what is shown, not what was chosen
Object.defineProperty(w, 'innerWidth', { configurable: true, value: 1200 }); Object.defineProperty(w, 'innerHeight', { configurable: true, value: 380 });
w.dispatchEvent(new w.Event('resize'));
assert.deepEqual(shape().slice(2), [640, 364]); assert.equal(kept.h, 384);
console.log('TEST 307 OK'); process.exit(0);
