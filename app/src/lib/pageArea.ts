// Geometry of Page Area: the page's rectangle on its scan, in pixels of the scan, kept on the
// scan however it's changed. The application keeps it there too (`PageRect::clamped`).

export interface Pt { x: number; y: number }
export interface Size { w: number; h: number }
/** Centre, size along its sides and angle (degrees, clockwise), in pixels of the scan. */
export interface Box { cx: number; cy: number; w: number; h: number; angle: number }
/** What a drag holds: a corner (0 top-left, clockwise) or a side (0 top, clockwise). */
export type Grip = "rotate" | "move" | { corner: number } | { side: number };

/** The most it can be turned, in degrees. */
const MOST_ANGLE = 45;
const turnable = (angle: number) => Math.min(MOST_ANGLE, Math.max(-MOST_ANGLE, angle));

/** The shortest side it can have on `scan`: 5 % of the scan's shorter side. */
export const minSide = (scan: Size) => 0.05 * Math.min(scan.w, scan.h);

/** The directions of its top side and of its left side downwards. */
export function axes(angle: number): [Pt, Pt] {
  const a = (angle * Math.PI) / 180;
  return [{ x: Math.cos(a), y: Math.sin(a) }, { x: -Math.sin(a), y: Math.cos(a) }];
}
export const at = (c: Pt, u: Pt, v: Pt, a: number, b: number): Pt => ({ x: c.x + u.x * a + v.x * b, y: c.y + u.y * a + v.y * b });
export const dot = (p: Pt, d: Pt) => p.x * d.x + p.y * d.y;
export const minus = (p: Pt, q: Pt): Pt => ({ x: p.x - q.x, y: p.y - q.y });

/** Top-left, top-right, bottom-right, bottom-left. */
export function corners(b: Box): Pt[] {
  const [u, v] = axes(b.angle);
  const c = { x: b.cx, y: b.cy };
  return [[-1, -1], [1, -1], [1, 1], [-1, 1]].map(([i, j]) => at(c, u, v, (i * b.w) / 2, (j * b.h) / 2));
}

/** A corner is off the scan (by more than rounding). */
export const sticksOut = (b: Box, scan: Size) =>
  corners(b).some((p) => p.x < -1e-3 || p.y < -1e-3 || p.x > scan.w + 1e-3 || p.y > scan.h + 1e-3);

/** How far corner `p` is off the scan, across and down, each with how much a unit of the
 * corner's two sides (`u`, `v`) moves it that way. */
const over = (p: Pt, scan: Size, u: Pt, v: Pt) =>
  [[Math.max(-p.x, p.x - scan.w), u.x, v.x], [Math.max(-p.y, p.y - scan.h), u.y, v.y]] as const;

/** How much of the way from `good` (on the scan) to `wanted` stays on the scan. */
function share(good: Pt, wanted: Pt, scan: Size): number {
  let t = 1;
  for (const [a, b, end] of [[good.x, wanted.x, scan.w], [good.y, wanted.y, scan.h]]) {
    if (b > end + 1e-9) t = Math.min(t, (end - a) / (b - a));
    if (b < -1e-9) t = Math.min(t, a / (a - b));
  }
  return Math.max(t, 0);
}

/** Kept on the scan: the sides that stick out are pulled in, the others stay, and it's at
 * least `minSide` long each way (as `PageRect::clamped`). */
export function inside(b: Box, scan: Size): Box {
  const least = minSide(scan) / 2;
  const angle = turnable(b.angle);
  const [u, v] = axes(angle);
  // Room for the smallest area around the centre, turned like this.
  const margin = least * (Math.abs(u.x) + Math.abs(u.y));
  const c = {
    x: Math.min(Math.max(b.cx, margin), scan.w - margin),
    y: Math.min(Math.max(b.cy, margin), scan.h - margin),
  };
  // Distances from the centre to the left, right, top and bottom sides, which stay where they
  // were when the centre moves.
  const moved = minus(c, { x: b.cx, y: b.cy });
  const [mu, mv] = [dot(moved, u), dot(moved, v)];
  const [hw, hh] = [Math.max(b.w / 2, least), Math.max(b.h / 2, least)];
  let d = [hw + mu, hw - mu, hh + mv, hh - mv];
  const sides = [[0, 2], [1, 2], [1, 3], [0, 3]];
  const corner = (d: number[], [a, b]: number[]) => at(c, u, v, a === 0 ? -d[0] : d[1], b === 2 ? -d[2] : d[3]);
  for (let round = 0; round < 8; round++) {
    let pulled = false;
    for (const [aSide, bSide] of sides) {
      for (const [out, alongU, alongV] of over(corner(d, [aSide, bSide]), scan, u, v)) {
        if (out <= 1e-9) continue;
        const [side, along] = Math.abs(alongU) >= Math.abs(alongV) ? [aSide, alongU] : [bSide, alongV];
        // It can pass the centre, but not come nearer the opposite side than the smallest size.
        d[side] = Math.max(d[side] - out / Math.abs(along), 2 * least - d[side ^ 1]);
        pulled = true;
      }
    }
    if (!pulled) break;
  }
  // What a side at its shortest couldn't take: all of them, towards the smallest area.
  const t = Math.min(...sides.map((s) => share(corner([least, least, least, least], s), corner(d, s), scan)));
  d = d.map((x) => least + (x - least) * t);
  const centre = at(c, u, v, (d[1] - d[0]) / 2, (d[3] - d[2]) / 2);
  return { cx: centre.x, cy: centre.y, w: d[0] + d[1], h: d[2] + d[3], angle };
}

/** Kept on the scan by moving it in, its size and angle kept; only what's bigger than the
 * scan is pulled in. */
export function within(b: Box, scan: Size): Box {
  const c = corners(b);
  const xs = c.map((p) => p.x), ys = c.map((p) => p.y);
  const shift = (lo: number, hi: number, side: number) =>
    hi - lo >= side ? side / 2 - (lo + hi) / 2 : Math.max(-lo, 0) - Math.max(hi - side, 0);
  const dx = shift(Math.min(...xs), Math.max(...xs), scan.w), dy = shift(Math.min(...ys), Math.max(...ys), scan.h);
  return inside({ ...b, cx: b.cx + dx, cy: b.cy + dy }, scan);
}

/** `start` (on the scan) with grip `grip` dragged from `from` to `to`, kept on the scan: moved
 * whole, it stops at the edge; a corner or side stops there too, and the opposite one stays
 * where it is; turned, what sticks out is pulled in. `fine`: turned in half degrees. */
export function placed(start: Box, grip: Grip, from: Pt, to: Pt, scan: Size, fine = false): Box {
  const [u, v] = axes(start.angle);
  const c = { x: start.cx, y: start.cy };
  const d = minus(to, from);
  if (grip === "move") return within({ ...start, cx: start.cx + d.x, cy: start.cy + d.y }, scan);
  if (grip === "rotate") {
    const a0 = Math.atan2(from.y - c.y, from.x - c.x), a1 = Math.atan2(to.y - c.y, to.x - c.x);
    let angle = start.angle + ((a1 - a0) * 180) / Math.PI;
    angle = ((angle + 540) % 360) - 180;
    if (fine) angle = Math.round(angle * 2) / 2;
    return inside({ ...start, angle }, scan);
  }
  const min = minSide(scan);
  /** How long a side from `p` towards `dir` can be. */
  const room = (p: Pt, dir: Pt) => Math.min(
    ...[[p.x, dir.x, scan.w], [p.y, dir.y, scan.h]].map(([a, by, end]) => (by > 1e-9 ? (end - a) / by : by < -1e-9 ? -a / by : Infinity)),
  );
  // Which way each side grows from the fixed corner; 0: that size stays.
  const sx = "corner" in grip ? (grip.corner === 1 || grip.corner === 2 ? 1 : -1) : grip.side === 1 ? 1 : grip.side === 3 ? -1 : 0;
  const sy = "corner" in grip ? (grip.corner >= 2 ? 1 : -1) : grip.side === 2 ? 1 : grip.side === 0 ? -1 : 0;
  let w = Math.max(min, start.w + sx * dot(d, u)), h = Math.max(min, start.h + sy * dot(d, v));
  // The corners that stay stop it first; `start` is on the scan, so its size always fits.
  const still = corners(start).filter((_, i) => (sx === 0 || (i === 1 || i === 2) !== (sx > 0)) && (sy === 0 || (i >= 2) !== (sy > 0)));
  const du = { x: u.x * sx, y: u.y * sx }, dv = { x: v.x * sy, y: v.y * sy };
  if (sx) w = Math.min(w, Math.max(start.w, Math.min(...still.map((p) => room(p, du)))));
  if (sy) h = Math.min(h, Math.max(start.h, Math.min(...still.map((p) => room(p, dv)))));
  if (sx && sy) {
    // The dragged corner: off the scan, the side that moves it most that way is shortened.
    const corner = (w: number, h: number) => at(still[0], du, dv, w, h);
    for (let round = 0; round < 50; round++) {
      let pulled = false;
      for (const i of [0, 1]) {
        const [out, alongU, alongV] = over(corner(w, h), scan, du, dv)[i];
        if (out <= 1e-9) continue;
        if (Math.abs(alongU) >= Math.abs(alongV)) w = Math.max(w - out / Math.abs(alongU), min);
        else h = Math.max(h - out / Math.abs(alongV), min);
        pulled = true;
      }
      if (!pulled) break;
    }
    const t = share(corner(min, min), corner(w, h), scan);
    w = min + (w - min) * t;
    h = min + (h - min) * t;
  }
  const centre = at(c, u, v, (sx * (w - start.w)) / 2, (sy * (h - start.h)) / 2);
  return { ...start, cx: centre.x, cy: centre.y, w, h };
}
