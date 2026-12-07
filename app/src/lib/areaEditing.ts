// Geometry for editing image areas on the scan (the Swift version's FigureEditing): which
// part of an area a point grabs, and the area after a drag. Everything in shares of the page
// (0…1), origin top-left. The application checks an area again when it's saved.

export interface Pt { x: number; y: number }
export interface Quad { topLeft: Pt; topRight: Pt; bottomRight: Pt; bottomLeft: Pt }

/** What a drag moves: the whole area, a corner (0 top-left, clockwise) or an edge (edge i
 * joins corners i and i + 1: 0 top, 1 right, 2 bottom, 3 left). */
export type Part = { kind: "body" } | { kind: "corner"; index: number } | { kind: "edge"; index: number };

/** The smallest area, as a share of the page's width and height. */
export const MIN_SIZE = 0.02;

export const points = (q: Quad): Pt[] => [q.topLeft, q.topRight, q.bottomRight, q.bottomLeft];
export const quadOf = (p: Pt[]): Quad => ({ topLeft: p[0], topRight: p[1], bottomRight: p[2], bottomLeft: p[3] });

export function boundingBox(q: Quad): { x: number; y: number; width: number; height: number } {
  const ps = points(q);
  const xs = ps.map((p) => p.x), ys = ps.map((p) => p.y);
  const [x, y] = [Math.min(...xs), Math.min(...ys)];
  return { x, y, width: Math.max(...xs) - x, height: Math.max(...ys) - y };
}

const cross = (o: Pt, a: Pt, b: Pt) => (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x);

/** Convex with its corners in order, as the application checks it (`Quad::is_convex`): every
 * turn along the corners goes clockwise on screen (top-left, top-right, bottom-right,
 * bottom-left). A mirrored area (an edge pushed past the opposite one) is convex but turns
 * the other way, and the application refuses it. */
export function isConvex(q: Quad): boolean {
  const p = points(q);
  return p.every((_, i) => cross(p[i], p[(i + 1) % 4], p[(i + 2) % 4]) >= 1e-9);
}

export function area(q: Quad): number {
  const p = points(q);
  let sum = 0;
  for (let i = 0; i < 4; i++) sum += p[i].x * p[(i + 1) % 4].y - p[(i + 1) % 4].x * p[i].y;
  return Math.abs(sum) / 2;
}

export function contains(q: Quad, pt: Pt): boolean {
  const p = points(q);
  const turns = p.map((a, i) => cross(a, p[(i + 1) % 4], pt));
  return turns.every((t) => t >= 0) || turns.every((t) => t <= 0);
}

/** On the page, convex with its corners in order, and big enough: the application's own rule
 * (`figures::is_usable`), so an area shown while dragging is one that saves. */
export function isUsable(q: Quad): boolean {
  const b = boundingBox(q);
  const onPage = points(q).every((p) => p.x >= 0 && p.x <= 1 && p.y >= 0 && p.y <= 1);
  return onPage && isConvex(q) && b.width >= MIN_SIZE && b.height >= MIN_SIZE && area(q) >= MIN_SIZE * MIN_SIZE;
}

/** The part of `q` at `pt`: a corner or an edge within `grab` (the handle's size in shares of
 * the page's width and height, for the zoom), or the inside; null outside it. */
export function partAt(pt: Pt, q: Quad, grab: { w: number; h: number }): Part | null {
  // No handles to grab: only the inside counts.
  if (grab.w <= 0 || grab.h <= 0) return contains(q, pt) ? { kind: "body" } : null;
  const p = points(q);
  const corner = p.findIndex((a) => Math.abs(pt.x - a.x) <= grab.w && Math.abs(pt.y - a.y) <= grab.h);
  if (corner >= 0) return { kind: "corner", index: corner };
  // Distance to an edge in handle sizes, so it works for any page shape.
  const sx = 1 / grab.w, sy = 1 / grab.h;
  const distance = (a: Pt, b: Pt) => {
    const [ax, ay, bx, by, px, py] = [a.x * sx, a.y * sy, b.x * sx, b.y * sy, pt.x * sx, pt.y * sy];
    const [dx, dy] = [bx - ax, by - ay];
    const t = Math.max(0, Math.min(1, ((px - ax) * dx + (py - ay) * dy) / Math.max(dx * dx + dy * dy, 1e-12)));
    return Math.hypot(px - (ax + t * dx), py - (ay + t * dy));
  };
  const edge = [0, 1, 2, 3].find((i) => distance(p[i], p[(i + 1) % 4]) <= 1);
  if (edge !== undefined) return { kind: "edge", index: edge };
  return contains(q, pt) ? { kind: "body" } : null;
}

const clamp01 = (v: number) => Math.min(Math.max(v, 0), 1);

/** `q` after dragging `part` by (dx, dy), kept on the page; null if it wouldn't be usable. */
export function dragged(q: Quad, part: Part, dx: number, dy: number): Quad | null {
  const p = points(q).map((a) => ({ ...a }));
  if (part.kind === "body") {
    const b = boundingBox(q);
    const mx = Math.min(Math.max(dx, -b.x), 1 - (b.x + b.width));
    const my = Math.min(Math.max(dy, -b.y), 1 - (b.y + b.height));
    return quadOf(p.map((a) => ({ x: a.x + mx, y: a.y + my })));
  }
  if (part.kind === "corner") {
    const a = p[part.index];
    p[part.index] = { x: clamp01(a.x + dx), y: clamp01(a.y + dy) };
  } else {
    const [i, j] = [part.index, (part.index + 1) % 4];
    const mx = Math.min(Math.max(dx, -Math.min(p[i].x, p[j].x)), 1 - Math.max(p[i].x, p[j].x));
    const my = Math.min(Math.max(dy, -Math.min(p[i].y, p[j].y)), 1 - Math.max(p[i].y, p[j].y));
    for (const k of [i, j]) p[k] = { x: p[k].x + mx, y: p[k].y + my };
  }
  const result = quadOf(p);
  return isUsable(result) ? result : null;
}

/** `q` after pushing edge `index` in or out by the drag (dx, dy) along the edge's normal
 * (in pixels of a page of size `s`): each of its corners slides along its other side, so
 * the edge stays parallel, the opposite edge stays put and every angle stays as it was (a
 * rectangle stays a rectangle). Stopped at the page's edge; null if it wouldn't be usable. */
export function pushed(q: Quad, index: number, dx: number, dy: number, s: Size): Quad | null {
  const p = points(q).map((a) => ({ x: a.x * s.w, y: a.y * s.h }));
  const [i, j] = [index, (index + 1) % 4];
  const e = { x: p[j].x - p[i].x, y: p[j].y - p[i].y };
  const len = Math.hypot(e.x, e.y);
  if (len < 1e-9) return null;
  // The normal, pointing out of the area (away from its other corners).
  let n = { x: -e.y / len, y: e.x / len };
  const rest = p[(index + 2) % 4];
  if ((rest.x - p[i].x) * n.x + (rest.y - p[i].y) * n.y > 0) n = { x: -n.x, y: -n.y };
  // How far a corner moves per pixel the edge moves: along its other side.
  const slide = (k: number, other: number) => {
    const d = { x: p[k].x - p[other].x, y: p[k].y - p[other].y };
    const along = d.x * n.x + d.y * n.y;
    return Math.abs(along) < 1e-6 * Math.hypot(d.x, d.y) ? n : { x: d.x / along, y: d.y / along };
  };
  const moves: [number, Pt][] = [[i, slide(i, (index + 3) % 4)], [j, slide(j, (index + 2) % 4)]];
  let t = (dx * s.w) * n.x + (dy * s.h) * n.y;
  // Stopped where a corner would leave the page.
  for (const [k, v] of moves) {
    for (const [at, step, size] of [[p[k].x, v.x, s.w], [p[k].y, v.y, s.h]] as const) {
      if (at + t * step > size) t = (size - at) / step;
      if (at + t * step < 0) t = -at / step;
    }
  }
  for (const [k, v] of moves) p[k] = { x: p[k].x + t * v.x, y: p[k].y + t * v.y };
  const result = quadOf(p.map((a) => ({ x: clamp01(a.x / s.w), y: clamp01(a.y / s.h) })));
  // Pushed through the opposite edge, it would come out mirrored.
  const turnsWay = (r: Quad) => Math.sign(cross(r.topLeft, r.topRight, r.bottomRight));
  return isUsable(result) && turnsWay(result) === turnsWay(q) ? result : null;
}

/** The area between two points of a drag, on the page. */
export function rectQuad(a: Pt, b: Pt): Quad {
  const [x0, x1] = [clamp01(Math.min(a.x, b.x)), clamp01(Math.max(a.x, b.x))];
  const [y0, y1] = [clamp01(Math.min(a.y, b.y)), clamp01(Math.max(a.y, b.y))];
  return quadOf([{ x: x0, y: y0 }, { x: x1, y: y0 }, { x: x1, y: y1 }, { x: x0, y: y1 }]);
}

/** A drawn area big enough to keep (else the drag was a click). */
export function isBigEnough(q: Quad): boolean {
  const b = boundingBox(q);
  return b.width >= MIN_SIZE && b.height >= MIN_SIZE;
}

// MARK: Turning and snapping
// These work in pixels (`size`: the page's size), so right angles stay right on any page
// shape; the quads go in and out in shares of the page.

export interface Size { w: number; h: number }
/** A guide line shown while snapping, in shares of the page. */
export type Guide = [Pt, Pt];

const toPx = (p: Pt, s: Size): Pt => ({ x: p.x * s.w, y: p.y * s.h });
const toShare = (p: Pt, s: Size): Pt => ({ x: p.x / s.w, y: p.y / s.h });
const DEG = Math.PI / 180;
/** Rounding slack at the page's edges taken off. */
const onto = (q: Quad) => quadOf(points(q).map((p) => ({ x: clamp01(p.x), y: clamp01(p.y) })));
const onPage = (q: Quad) => points(q).every((p) => p.x >= -1e-9 && p.x <= 1 + 1e-9 && p.y >= -1e-9 && p.y <= 1 + 1e-9);

/** The middle of the corners. */
export function centre(q: Quad): Pt {
  const p = points(q);
  return { x: p.reduce((a, b) => a + b.x, 0) / 4, y: p.reduce((a, b) => a + b.y, 0) / 4 };
}

/** The angle of the top edge in degrees (clockwise, as the screen's y goes down). */
export function quadAngle(q: Quad, s: Size): number {
  const a = toPx(q.topLeft, s), b = toPx(q.topRight, s);
  return Math.atan2(b.y - a.y, b.x - a.x) / DEG;
}

/** `a` brought within ±45° of a multiple of 90°: the turn away from upright. */
export function offRight(a: number): number {
  return a - Math.round(a / 90) * 90;
}

function rotated(q: Quad, by: number, s: Size): Quad {
  const c = toPx(centre(q), s);
  const [cos, sin] = [Math.cos(by * DEG), Math.sin(by * DEG)];
  return quadOf(points(q).map((p) => {
    const d = { x: p.x * s.w - c.x, y: p.y * s.h - c.y };
    return toShare({ x: c.x + d.x * cos - d.y * sin, y: c.y + d.x * sin + d.y * cos }, s);
  }));
}

/** `q` (turned) brought onto the page `s` as the page area is (`PageRect::clamped`): the turn
 * stays, and a rectangle's sides that leave the page are pulled in, each by itself, so it
 * keeps its angle and as much of itself as fits; any other shape is shrunk around its middle.
 * Worked out from where the drag started, so an area pulled in at the page's edge springs back
 * when turned back. */
export function keptOnPage(q: Quad, s: Size): Quad {
  if (onPage(q)) return q;
  const p = points(q).map((x) => toPx(x, s));
  const c = toPx(centre(q), s);
  const fits = (x: Pt) => x.x >= 0 && x.x <= s.w && x.y >= 0 && x.y <= s.h;
  const e0 = { x: p[1].x - p[0].x, y: p[1].y - p[0].y }, e1 = { x: p[2].x - p[1].x, y: p[2].y - p[1].y };
  const w = Math.hypot(e0.x, e0.y), h = Math.hypot(e1.x, e1.y);
  const rectangle = w > 1e-9 && h > 1e-9 && Math.abs(e0.x * e1.x + e0.y * e1.y) < 1e-6 * w * h
    && Math.hypot(p[0].x + e1.x - p[3].x, p[0].y + e1.y - p[3].y) < 1e-6 * (w + h);
  if (rectangle && fits(c)) {
    const u = { x: e0.x / w, y: e0.y / w }, v = { x: e1.x / h, y: e1.y / h };
    // Distances from the middle to the left, right, top and bottom sides.
    const d = [w / 2, w / 2, h / 2, h / 2];
    const corners = [[0, 2], [1, 2], [1, 3], [0, 3]];
    const corner = ([a, b]: number[]) => {
      const [i, j] = [a === 0 ? -d[0] : d[1], b === 2 ? -d[2] : d[3]];
      return { x: c.x + u.x * i + v.x * j, y: c.y + u.y * i + v.y * j };
    };
    for (let round = 0; round < 8; round++) {
      let moved = false;
      for (const [aSide, bSide] of corners) {
        const k = corner([aSide, bSide]);
        for (const [out, alongU, alongV] of [[Math.max(-k.x, k.x - s.w), u.x, v.x], [Math.max(-k.y, k.y - s.h), u.y, v.y]]) {
          if (out <= 1e-9) continue;
          // The side the corner moves most along goes in; what it can't take, the other.
          const [first, then] = Math.abs(alongU) >= Math.abs(alongV) ? [[aSide, alongU], [bSide, alongV]] : [[bSide, alongV], [aSide, alongU]];
          let left = out;
          for (const [side, along] of [first, then]) {
            if (Math.abs(along) < 1e-9 || left <= 1e-9) continue;
            const by = Math.min(left / Math.abs(along), Math.max(0, d[side] - 0.5));
            d[side] -= by;
            left -= by * Math.abs(along);
          }
          moved = true;
        }
      }
      if (!moved) break;
    }
    return quadOf(corners.map((k) => toShare(corner(k), s)));
  }
  // Any other shape: as big as fits, around its middle.
  const room = (from: number, by: number, end: number) => (by > 1e-9 ? (end - from) / by : by < -1e-9 ? -from / by : Infinity);
  const k = Math.max(0, Math.min(1, ...p.map((x) => Math.min(room(c.x, x.x - c.x, s.w), room(c.y, x.y - c.y, s.h)))));
  return quadOf(p.map((x) => toShare({ x: c.x + (x.x - c.x) * k, y: c.y + (x.y - c.y) * k }, s)));
}

/** ⌥-dragging a corner from `from` to `to`: `q` turned around its centre by the angle the
 * pointer went round it. `snap` (Shift): the area's angle in 0.5° steps, and upright when
 * within 1°. The turn always follows the pointer: corners that would leave the page are
 * brought onto it as the page area's are (`keptOnPage`). Null only if too little is left. */
export function turned(q: Quad, from: Pt, to: Pt, s: Size, snap: boolean): { quad: Quad; guide: Guide | null } | null {
  const c = toPx(centre(q), s), a = toPx(from, s), b = toPx(to, s);
  let by = (Math.atan2(b.y - c.y, b.x - c.x) - Math.atan2(a.y - c.y, a.x - c.x)) / DEG;
  let guide: Guide | null = null;
  if (snap) {
    const start = quadAngle(q, s);
    const off = offRight(start + by);
    const snapped = Math.abs(off) < 1 ? 0 : Math.round(off * 2) / 2;
    by += snapped - off;
    if (snapped === 0) {
      // Upright: a line through the middle along the top edge's direction.
      const m = centre(q);
      const turnedTop = offRight(start + by) === 0 && Math.abs(Math.cos((start + by) * DEG)) > 0.5;
      guide = turnedTop ? [{ x: 0, y: m.y }, { x: 1, y: m.y }] : [{ x: m.x, y: 0 }, { x: m.x, y: 1 }];
    }
  }
  const quad = onto(keptOnPage(rotated(q, by, s), s));
  return isUsable(quad) ? { quad, guide } : null;
}

/** A place a Shift-dragged corner sticks to: a line, or the circle its neighbours see each
 * other across at a right angle (Thales). */
type Line = { kind: "level"; at: number; with: Pt } | { kind: "plumb"; at: number; with: Pt };
type Circle = { kind: "right"; centre: Pt; radius: number };
type Target = Line | Circle;

function distanceTo(t: Target, p: Pt): number {
  if (t.kind === "level") return Math.abs(p.y - t.at);
  if (t.kind === "plumb") return Math.abs(p.x - t.at);
  return Math.abs(Math.hypot(p.x - t.centre.x, p.y - t.centre.y) - t.radius);
}

function nearestOn(t: Target, p: Pt): Pt {
  if (t.kind === "level") return { x: p.x, y: t.at };
  if (t.kind === "plumb") return { x: t.at, y: p.y };
  const d = Math.hypot(p.x - t.centre.x, p.y - t.centre.y) || 1;
  return { x: t.centre.x + ((p.x - t.centre.x) / d) * t.radius, y: t.centre.y + ((p.y - t.centre.y) / d) * t.radius };
}

/** Where two targets meet. */
function meeting(a: Target, b: Target): Pt[] {
  if (a.kind === "right" && b.kind === "right") return [];
  if (a.kind === "right" || b.kind === "right") {
    const [c, l] = (a.kind === "right" ? [a, b] : [b, a]) as [Circle, Line];
    const off = l.kind === "level" ? l.at - c.centre.y : l.at - c.centre.x;
    if (Math.abs(off) > c.radius) return [];
    const half = Math.sqrt(c.radius * c.radius - off * off);
    return l.kind === "level"
      ? [{ x: c.centre.x - half, y: l.at }, { x: c.centre.x + half, y: l.at }]
      : [{ x: l.at, y: c.centre.y - half }, { x: l.at, y: c.centre.y + half }];
  }
  if (a.kind === b.kind) return [];
  const [la, lb] = [a as Line, b as Line];
  return la.kind === "level" ? [{ x: lb.at, y: la.at }] : [{ x: la.at, y: lb.at }];
}

/** Shift-dragging corner `index` to `to`: the corner moves freely but sticks, within `reach`
 * pixels, to where its angle is a right angle, where it's level with a neighbouring corner
 * and where it's plumb with one, and to where two of those meet. Past the page's edge the
 * corner stays on the edge and sticks to those places along it: it's the corner that
 * decides, not the pointer. The guides: a line to each corner it's level or plumb with, a
 * right-angle mark at the corner. Null if it would be unusable. */
export function snappedCorner(q: Quad, index: number, to: Pt, s: Size, reach: number): { quad: Quad; guide: Guide[] } | null {
  const p = points(q).map((x) => toPx(x, s));
  const a = p[(index + 3) % 4], b = p[(index + 1) % 4];
  const pointer = toPx(to, s);
  // The corner can go no further than the page's edge.
  const t = { x: Math.min(Math.max(pointer.x, 0), s.w), y: Math.min(Math.max(pointer.y, 0), s.h) };
  const targets: Target[] = [
    { kind: "right", centre: { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 }, radius: Math.hypot(b.x - a.x, b.y - a.y) / 2 },
    ...[a, b].flatMap((n): Target[] => [{ kind: "level", at: n.y, with: n }, { kind: "plumb", at: n.x, with: n }]),
  ];
  const edges: Line[] = [];
  if (t.x !== pointer.x) edges.push({ kind: "plumb", at: t.x, with: t });
  if (t.y !== pointer.y) edges.push({ kind: "level", at: t.y, with: t });
  let at = t;
  let held: Target[] = [];
  if (edges.length) {
    // Held on an edge (or in a page corner, where it can't move): the places on it.
    if (edges.length === 1) {
      let best = Infinity;
      for (const x of targets) {
        for (const m of meeting(edges[0], x)) {
          const d = Math.hypot(m.x - t.x, m.y - t.y);
          if (d <= reach && d < best) { best = d; at = m; held = [x]; }
        }
      }
    }
    return placedCorner(p, index, at, targets, held, a, b, s, reach);
  }
  const near = targets.filter((x) => distanceTo(x, t) <= reach);
  // Two targets meeting within reach win over one.
  let best = Infinity;
  for (let i = 0; i < near.length; i++) {
    for (let j = i + 1; j < near.length; j++) {
      for (const m of meeting(near[i], near[j])) {
        const d = Math.hypot(m.x - t.x, m.y - t.y);
        if (d <= reach * Math.SQRT2 && d < best) { best = d; at = m; held = [near[i], near[j]]; }
      }
    }
  }
  if (!held.length && near.length) {
    const one = near.reduce((x, y) => (distanceTo(y, t) < distanceTo(x, t) ? y : x));
    at = nearestOn(one, t);
    held = [one];
  }
  return placedCorner(p, index, at, targets, held, a, b, s, reach);
}

/** The quad with corner `index` (of `p`, in pixels) at `at`, and the guides of the targets
 * it holds to. */
function placedCorner(
  p: Pt[], index: number, at: Pt, targets: Target[], held: Target[], a: Pt, b: Pt, s: Size, reach: number,
): { quad: Quad; guide: Guide[] } | null {
  // Also every other target the corner ended up on (level with A and plumb with B at once…).
  held = targets.filter((x) => held.includes(x) || distanceTo(x, at) < 1e-6);
  const out = [...p];
  out[index] = at;
  const placed = quadOf(out.map((x) => toShare(x, s)));
  const quad = onto(placed);
  if (!onPage(placed) || !isUsable(quad)) return null;
  const guide: Guide[] = [];
  for (const x of held) {
    if (x.kind !== "right") {
      // From the matching corner a little past the dragged one.
      const w = x.with;
      guide.push([toShare(w, s), toShare({ x: at.x + (at.x - w.x) * 0.15, y: at.y + (at.y - w.y) * 0.15 }, s)]);
    } else {
      // A small square in the corner's angle.
      const unit = (n: Pt) => {
        const d = Math.hypot(n.x - at.x, n.y - at.y) || 1;
        return { x: (n.x - at.x) / d, y: (n.y - at.y) / d };
      };
      const k = Math.min(reach * 1.5, Math.hypot(a.x - at.x, a.y - at.y) / 3, Math.hypot(b.x - at.x, b.y - at.y) / 3);
      const [u, v] = [unit(a), unit(b)];
      const pu = { x: at.x + u.x * k, y: at.y + u.y * k }, pv = { x: at.x + v.x * k, y: at.y + v.y * k };
      const pw = { x: pu.x + v.x * k, y: pu.y + v.y * k };
      guide.push([toShare(pu, s), toShare(pw, s)], [toShare(pw, s), toShare(pv, s)]);
    }
  }
  return { quad, guide };
}
