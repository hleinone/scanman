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

/** Convex: every turn along the corners goes the same way. */
export function isConvex(q: Quad): boolean {
  const p = points(q);
  const turns = p.map((_, i) => cross(p[i], p[(i + 1) % 4], p[(i + 2) % 4]));
  return turns.every((t) => t > 0) || turns.every((t) => t < 0);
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

/** Convex and big enough. */
export function isUsable(q: Quad): boolean {
  const b = boundingBox(q);
  return isConvex(q) && b.width >= MIN_SIZE && b.height >= MIN_SIZE && area(q) >= MIN_SIZE * MIN_SIZE;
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

/** ⌥-dragging a corner from `from` to `to`: `q` turned around its centre by the angle the
 * pointer went round it. `snap` (Shift): the area's angle in 0.5° steps, and upright when
 * within 1°. Null if it would leave the page. */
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
  const quad = rotated(q, by, s);
  return onPage(quad) && isUsable(quad) ? { quad, guide } : null;
}

/** The rectangle with its corner `index` at `to` and the opposite corner where it is, its
 * sides turned by `angle`; each of the moved corner's neighbours takes the side nearest its
 * old one. */
function rectangle(q: Quad, index: number, to: Pt, angle: number, s: Size): Quad {
  const p = points(q).map((x) => toPx(x, s));
  const d = p[(index + 2) % 4];
  const u = { x: Math.cos(angle * DEG), y: Math.sin(angle * DEG) };
  const v = { x: -u.y, y: u.x };
  const t = toPx(to, s);
  const along = (axis: Pt) => {
    const k = (t.x - d.x) * axis.x + (t.y - d.y) * axis.y;
    return { x: d.x + k * axis.x, y: d.y + k * axis.y };
  };
  const next = p[(index + 1) % 4];
  const toNext = { x: next.x - d.x, y: next.y - d.y };
  const nextOnU = Math.abs(toNext.x * u.x + toNext.y * u.y) >= Math.abs(toNext.x * v.x + toNext.y * v.y);
  const [nextAxis, prevAxis] = nextOnU ? [u, v] : [v, u];
  const out = [...p];
  out[(index + 1) % 4] = along(nextAxis);
  out[(index + 3) % 4] = along(prevAxis);
  const n = out[(index + 1) % 4], m = out[(index + 3) % 4];
  out[index] = { x: n.x + m.x - d.x, y: n.y + m.y - d.y };
  return quadOf(out.map((x) => toShare(x, s)));
}

/** The angle of the sides at the corner opposite `index` (which stays), within ±45°. */
function oppositeAngle(q: Quad, index: number, s: Size): number {
  const p = points(q).map((x) => toPx(x, s));
  const d = p[(index + 2) % 4];
  // The mean of the two sides' angles, taken modulo 90° (as a mean of 4θ on the circle).
  let [x, y] = [0, 0];
  for (const n of [p[(index + 1) % 4], p[(index + 3) % 4]]) {
    const a = Math.atan2(n.y - d.y, n.x - d.x) * 4;
    x += Math.cos(a);
    y += Math.sin(a);
  }
  return Math.atan2(y, x) / 4 / DEG;
}

/** Within this of upright, the area's own sides count as upright with the page. */
export const NEAR_UPRIGHT = 2;

/** Shift-dragging corner `index` to `to`: a rectangle (right angles at every corner) with the
 * opposite corner where it is. Its sides go along the sides there, or upright with the page
 * when those are within `NEAR_UPRIGHT`° of it. The guides run along the moved corner's two
 * sides. Null if it would leave the page or be too small. */
export function snappedCorner(q: Quad, index: number, to: Pt, s: Size): { quad: Quad; guide: Guide[] } | null {
  const own = oppositeAngle(q, index, s);
  const quad = rectangle(q, index, to, Math.abs(own) < NEAR_UPRIGHT ? 0 : own, s);
  if (!onPage(quad) || !isUsable(quad)) return null;
  const p = points(quad);
  const corner = p[index];
  const beyond = (from: Pt) => ({ x: corner.x + (corner.x - from.x) * 0.25, y: corner.y + (corner.y - from.y) * 0.25 });
  const guide: Guide[] = [p[(index + 1) % 4], p[(index + 3) % 4]].map((n) => [n, beyond(n)]);
  return { quad, guide };
}
