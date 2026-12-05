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
  const p = points(q);
  const corner = p.findIndex((a) => Math.abs(pt.x - a.x) <= grab.w && Math.abs(pt.y - a.y) <= grab.h);
  if (corner >= 0) return { kind: "corner", index: corner };
  // Distance to an edge in handle sizes, so it works for any page shape.
  const sx = grab.w > 0 ? 1 / grab.w : 1, sy = grab.h > 0 ? 1 / grab.h : 1;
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
