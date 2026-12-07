// The scan following the document text (the Swift version's ScrollSync, its moving part).
// Where each block of the text starts on its page's scan comes from the application
// (`api.scanPlaces`, worked out in Rust); here, as the text scrolls, the reading line's page
// and where on its scan it is, between the blocks' places.

/** Where a block of the text starts on its page's scan (0 top, 1 bottom). */
export interface Place {
  line: number;
  page: number;
  marker: boolean;
  y: number;
}

/** Where the eye reads, as a share of the visible height (0 the top): a third of the way down,
 * sliding to the top or bottom edge over the first and last screenful of scrolling (or half
 * the scrolling, for a short text), so every line of the text passes under it. */
export function readingLine(scrollTop: number, contentHeight: number, visibleHeight: number, base = 1 / 3): number {
  const range = contentHeight - visibleHeight;
  if (range <= 0 || visibleHeight <= 0) return base;
  const scrolled = Math.min(Math.max(scrollTop, 0), range);
  const ramp = Math.min(visibleHeight, range / 2);
  const left = range - scrolled;
  if (scrolled < ramp) return (base * scrolled) / ramp;
  if (left < ramp) return 1 - ((1 - base) * left) / ramp;
  return base;
}

/** How much faster than on average over its page the scan may move through a part of the
 * text: an image tag, one short line, covers a big area on the scan, so that area is spread
 * over the text around it instead of racing past. */
export const MAX_SCAN_SPEED = 3.5;

/** The scan places `ys` for text places `xs` (both increasing), changed so that between two
 * places the scan moves at most `cap` times its average speed: the excess goes to the nearest
 * parts with room for it. The first and last places stay. */
export function rateLimited(xs: number[], ys: number[], cap = MAX_SCAN_SPEED): number[] {
  const n = xs.length - 1;
  if (xs.length !== ys.length || n < 2) return ys;
  const [x0, xn, y0, yn] = [xs[0], xs[n], ys[0], ys[n]];
  if (!(xn > x0) || !(yn > y0)) return ys;
  const limit = (cap * (yn - y0)) / (xn - x0);
  const rise = ys.slice(0, n).map((y, i) => Math.max(ys[i + 1] - y, 0));
  const room = xs.slice(0, n).map((x, i) => (xs[i + 1] - x) * limit);
  for (let i = 0; i < n; i++) {
    if (rise[i] <= room[i]) continue;
    let excess = rise[i] - room[i];
    rise[i] = room[i];
    for (let d = 1; excess > 1e-12 && d <= n; d++) {
      for (const j of [i - d, i + d]) {
        if (j < 0 || j >= n) continue;
        const moved = Math.min(Math.max(room[j] - rise[j], 0), excess);
        rise[j] += moved;
        excess -= moved;
      }
    }
  }
  const out = [y0];
  for (const r of rise) out.push(out[out.length - 1] + r);
  const total = out[n] - y0;
  return out.map((y) => (total > 0 ? y0 + ((y - y0) * (yn - y0)) / total : y));
}

/** A knot: a place in the text (`x`, in pixels down the text) and where it is on the scan. */
export interface Knot { x: number; y: number }

/** Where on the scan `x` is along `knots` (increasing in x): each knot's place never going
 * back, rate limited, and between knots in proportion. */
export function scanY(knots: Knot[], x: number): number {
  if (!knots.length) return 0;
  const xs = knots.map((k) => k.x);
  const ys: number[] = [];
  for (const k of knots) ys.push(Math.max(k.y, ys.length ? ys[ys.length - 1] : 0));
  if (knots.length === 1 || x <= xs[0]) return ys[0];
  const limited = rateLimited(xs, ys);
  if (x >= xs[xs.length - 1]) return limited[limited.length - 1];
  let i = 0;
  while (i + 2 < xs.length && xs[i + 1] <= x) i++;
  const width = xs[i + 1] - xs[i];
  const through = width > 0 ? (x - xs[i]) / width : 1;
  return limited[i] + through * (limited[i + 1] - limited[i]);
}

/** The reading line's page and where on its scan it is. `top(line)` is a text line's top in
 * pixels down the text (or null where it isn't shown); `at` the reading line's, `end` the
 * text's bottom. */
export function follow(places: Place[], top: (line: number) => number | null, at: number, end: number):
  { page: number; y: number } | null {
  const shown = places.flatMap((p) => { const x = top(p.line); return x === null ? [] : [{ ...p, x }]; });
  if (!shown.length) return null;
  // The last block at or above the reading line, and its page's marker.
  let index = -1;
  while (index + 1 < shown.length && shown[index + 1].x <= at) index++;
  let marker = index;
  while (marker >= 0 && !shown[marker].marker) marker--;
  const page = marker >= 0 ? shown[marker].page : 1;
  const knots: Knot[] = [{ x: marker >= 0 ? shown[marker].x : 0, y: 0 }];
  let next = marker + 1;
  for (; next < shown.length && !shown[next].marker; next++) knots.push({ x: shown[next].x, y: shown[next].y });
  const bottom = next < shown.length ? shown[next].x : end;
  knots.push({ x: Math.max(bottom, knots[knots.length - 1].x), y: 1 });
  return { page, y: Math.min(Math.max(scanY(knots, at), 0), 1) };
}

/** The page the scrolled text shows: `found` (the reading line's, 1-based) only when it lies
 * the way the text was scrolled (`delta`, in pixels) from `shown`. Scrolling down never goes
 * back to an earlier page, nor up on to a later one, and a move under `jitter` (text flowing
 * again) goes nowhere. */
export function scrolledTo(shown: number, found: number, delta: number, jitter = 2): number {
  if (found === shown || shown < 1) return found;
  if (Math.abs(delta) < jitter) return shown;
  return delta > 0 === found > shown ? found : shown;
}
