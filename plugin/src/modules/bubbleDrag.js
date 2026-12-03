// bubbleDrag.js — the home page's topic bubbles: drag one onto another (or Shift+Enter on one, then Enter on the other) to combine them.
// A press only becomes a drag after a few pixels, so a plain click stays the single-topic click.
const SLOP = 4;

/**
 * @param {SVGSVGElement} svg
 * @param {{g: SVGGElement, glow: SVGElement, b: {x:number,y:number,r:number}}[]} items
 * @param {{ combine: (from: object, to: object, anchor: SVGGElement, done: () => void) => void, hint: (from: object, to: object|null) => void }} on
 */
export function wireBubbleDrag(svg, items, on) {
    let drag = null, picked = null, swallow = false;

    const point = (e) => { const m = svg.getScreenCTM(); if (!m) return { x: e.clientX, y: e.clientY }; const p = new DOMPoint(e.clientX, e.clientY).matrixTransform(m.inverse()); return { x: p.x, y: p.y }; };
    const shift = (it, dx, dy) => { [it.g, it.glow].forEach((n) => { n.style.transform = dx || dy ? `translate(${dx}px, ${dy}px)` : ''; }); };
    const targetAt = (it, x, y) => {
        let best = null, near = Infinity;
        for (const o of items) {
            if (o === it) continue;
            const d = Math.hypot(o.b.x - x, o.b.y - y);
            if (d < o.b.r + it.b.r * 0.4 && d < near) { best = o; near = d; }
        }
        return best;
    };
    const aim = (from, to) => { items.forEach((o) => o.g.classList.toggle('is-target', o === to)); on.hint(from, to); };
    // the held bubble is drawn above the others, and goes back to its place in the order (that is the tab order) afterwards
    const lift = (it) => { it.after = it.g.nextSibling; it.g.parentNode.append(it.g); };
    const lower = (it) => { if (it.after !== undefined) { it.g.parentNode.insertBefore(it.g, it.after); delete it.after; } };
    const rest = (it) => {
        lower(it);
        it.g.classList.remove('is-dragging'); it.g.classList.add('is-returning'); shift(it, 0, 0);
        setTimeout(() => it.g.classList.remove('is-returning'), 400);
        items.forEach((o) => o.g.classList.remove('is-target'));
        svg.classList.remove('is-dragging'); on.hint(it, null);
    };

    items.forEach((it) => {
        it.g.addEventListener('pointerdown', (e) => {
            swallow = false;
            if (e.button !== 0 || drag) return;
            drag = { it, id: e.pointerId, start: point(e), sx: e.clientX, sy: e.clientY, moved: false, to: null };
        });
        it.g.addEventListener('dragstart', (e) => e.preventDefault());
        it.g.addEventListener('keydown', (e) => {
            if (e.key === 'Escape' && picked) { e.preventDefault(); const p = picked; picked = null; p.g.classList.remove('is-picked'); on.hint(p, null); return; }
            if (e.key !== 'Enter' && e.key !== ' ') return;
            if (picked) {
                e.preventDefault(); e.stopImmediatePropagation();
                const from = picked; picked = null; from.g.classList.remove('is-picked');
                if (from !== it) on.combine(from, it, it.g, () => on.hint(from, null)); else on.hint(from, null);
            } else if (e.shiftKey && e.key === 'Enter') {
                e.preventDefault(); e.stopImmediatePropagation(); picked = it; it.g.classList.add('is-picked'); on.hint(it, null);
            }
        }, true);
    });
    svg.addEventListener('pointermove', (e) => {
        if (!drag || e.pointerId !== drag.id) return;
        if (!drag.moved) {
            if (Math.hypot(e.clientX - drag.sx, e.clientY - drag.sy) < SLOP) return;
            drag.moved = true; lift(drag.it); drag.it.g.classList.add('is-dragging'); svg.classList.add('is-dragging');
            try { svg.setPointerCapture(e.pointerId); } catch (_) { /* no capture: the drag still follows inside the strip */ }
        }
        const p = point(e), dx = p.x - drag.start.x, dy = p.y - drag.start.y;
        shift(drag.it, dx, dy);
        drag.to = targetAt(drag.it, drag.it.b.x + dx, drag.it.b.y + dy);
        aim(drag.it, drag.to);
    });
    const end = (e) => {
        if (!drag || e.pointerId !== drag.id) return;
        const d = drag; drag = null;
        if (!d.moved) return;
        swallow = true;   // the click that follows the release belongs to the drag
        setTimeout(() => { swallow = false; }, 0);
        if (d.to && e.type === 'pointerup') {
            d.to.g.classList.add('is-target'); svg.classList.remove('is-dragging');
            on.combine(d.it, d.to, d.to.g, () => rest(d.it));   // it stays on the target while the choice is open
        } else rest(d.it);
    };
    svg.addEventListener('pointerup', end);
    svg.addEventListener('pointercancel', end);
    // released outside the strip before the drag began
    svg.addEventListener('pointerleave', (e) => { if (drag && !drag.moved && e.pointerId === drag.id) drag = null; });
    svg.addEventListener('click', (e) => { if (swallow) { swallow = false; e.stopPropagation(); e.preventDefault(); } }, true);
}
