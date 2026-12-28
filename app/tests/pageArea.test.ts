import { test } from "node:test";
import assert from "node:assert/strict";
import { corners, inside, minSide, placed, within, type Box, type Grip } from "../src/lib/pageArea.ts";

const scan = { w: 2000, h: 2800 };
const near = (a: number, b: number, e = 1e-6) => Math.abs(a - b) < e;
const onScan = (b: Box, s = scan) => corners(b).every((p) => p.x > -1e-6 && p.y > -1e-6 && p.x < s.w + 1e-6 && p.y < s.h + 1e-6);
const sides = (b: Box) => ({ left: b.cx - b.w / 2, right: b.cx + b.w / 2, top: b.cy - b.h / 2, bottom: b.cy + b.h / 2 });
const from = { x: 0, y: 0 };

test("a side or corner dragged far off the scan stops at its edge, the opposite one stays", () => {
  const start: Box = { cx: 500, cy: 450, w: 600, h: 500, angle: 0 }; // 200…800 × 200…700
  const left = sides(placed(start, { side: 3 }, from, { x: -5000, y: 0 }, scan));
  assert.ok(near(left.left, 0) && near(left.right, 800) && near(left.top, 200) && near(left.bottom, 700), JSON.stringify(left));
  const corner = sides(placed(start, { corner: 0 }, from, { x: -5000, y: -5000 }, scan));
  assert.ok(near(corner.left, 0) && near(corner.top, 0) && near(corner.right, 800) && near(corner.bottom, 700), JSON.stringify(corner));
  const far = sides(placed(start, { corner: 2 }, from, { x: 9000, y: 9000 }, scan));
  assert.ok(near(far.left, 200) && near(far.top, 200) && near(far.right, 2000) && near(far.bottom, 2800), JSON.stringify(far));
  // One way at the edge, the other still follows the pointer.
  const along = sides(placed(start, { corner: 0 }, from, { x: -5000, y: 50 }, scan));
  assert.ok(near(along.left, 0) && near(along.top, 250), JSON.stringify(along));
});

test("a side pushed past the opposite one stops at the smallest size", () => {
  const start: Box = { cx: 100, cy: 450, w: 200, h: 500, angle: 0 };
  const b = placed(start, { side: 1 }, from, { x: -5000, y: 0 }, scan);
  assert.ok(near(b.w, minSide(scan)) && near(sides(b).left, 0));
});

test("moved whole, it keeps its size and angle", () => {
  for (const angle of [0, 7, -30]) {
    const start: Box = { cx: 900, cy: 1200, w: 600, h: 500, angle };
    const b = placed(start, "move", from, { x: -9000, y: 9000 }, scan);
    assert.ok(onScan(b) && near(b.w, 600) && near(b.h, 500) && b.angle === angle, JSON.stringify(b));
  }
});

test("sizes: moved in from the edges, and never bigger than the scan", () => {
  const paper = within({ cx: 100, cy: 100, w: 800, h: 1100, angle: 0 }, scan);
  assert.ok(near(sides(paper).left, 0) && near(sides(paper).top, 0) && near(paper.w, 800) && near(paper.h, 1100));
  const huge = within({ cx: 100, cy: 100, w: 90000, h: 300, angle: 0 }, scan);
  assert.ok(near(huge.w, 2000) && near(huge.h, 300) && onScan(huge));
});

test("off the scan, the sides that are on it stay", () => {
  const b = sides(inside({ cx: -50, cy: 500, w: 600, h: 400, angle: 0 }, scan)); // −350…250
  assert.ok(near(b.left, 0) && near(b.right, 250), JSON.stringify(b));
  // Turned too: only what sticks out is cut off.
  const turned = inside({ cx: -40, cy: 840, w: 600, h: 700, angle: 12 }, scan);
  assert.ok(onScan(turned) && turned.w > 150 && near(turned.h, 700), JSON.stringify(turned));
  assert.ok(onScan(inside({ cx: -5000, cy: 9000, w: 600, h: 400, angle: 20 }, scan)));
});

test("on the scan whatever is done to it, on any scan", () => {
  // Pseudo-random, the same every time.
  let seed = 7;
  const r = (lo: number, hi: number) => { seed = (seed * 48271) % 2147483647; return lo + ((hi - lo) * seed) / 2147483647; };
  const grips: Grip[] = ["move", "rotate", ...[0, 1, 2, 3].flatMap((i): Grip[] => [{ corner: i }, { side: i }])];
  for (const s of [scan, { w: 2800, h: 2000 }, { w: 300, h: 4000 }]) {
    for (let i = 0; i < 20000; i++) {
      const any: Box = { cx: r(-s.w, 2 * s.w), cy: r(-s.h, 2 * s.h), w: r(0, 2 * s.w), h: r(0, 2 * s.h), angle: i % 3 ? r(-60, 60) : 0 };
      const start = i % 2 ? inside(any, s) : within(any, s);
      assert.ok(onScan(start, s), `${JSON.stringify(any)} → ${JSON.stringify(start)}`);
      const grip = grips[i % grips.length];
      const to = { x: r(-2 * s.w, 2 * s.w), y: r(-2 * s.h, 2 * s.h) };
      const b = placed(start, grip, from, to, s);
      assert.ok(onScan(b, s), `${JSON.stringify(start)} ${JSON.stringify(grip)} ${JSON.stringify(to)} → ${JSON.stringify(b)}`);
      assert.ok(b.w >= minSide(s) - 1e-6 && b.h >= minSide(s) - 1e-6);
      if (typeof grip === "object") {
        // The corners not dragged along stay.
        const stays = "corner" in grip ? [(grip.corner + 2) % 4] : [(grip.side + 2) % 4, (grip.side + 3) % 4];
        const [p, q] = [corners(start), corners(b)];
        for (const k of stays) assert.ok(near(p[k].x, q[k].x, 1e-5) && near(p[k].y, q[k].y, 1e-5), `corner ${k} moved`);
      }
    }
  }
});
