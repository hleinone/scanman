import { test } from "node:test";
import assert from "node:assert/strict";
import {
  dragged, isBigEnough, isUsable, partAt, points, pushed, quadAngle, quadOf, rectQuad, snappedCorner, turned, type Quad,
} from "../src/lib/areaEditing.ts";

const square = rectQuad({ x: 0.2, y: 0.2 }, { x: 0.6, y: 0.5 });
const grab = { w: 0.01, h: 0.01 };

test("the part a point grabs", () => {
  assert.deepEqual(partAt({ x: 0.205, y: 0.195 }, square, grab), { kind: "corner", index: 0 });
  assert.deepEqual(partAt({ x: 0.6, y: 0.5 }, square, grab), { kind: "corner", index: 2 });
  assert.deepEqual(partAt({ x: 0.4, y: 0.505 }, square, grab), { kind: "edge", index: 2 });
  assert.deepEqual(partAt({ x: 0.4, y: 0.3 }, square, grab), { kind: "body" });
  assert.equal(partAt({ x: 0.8, y: 0.3 }, square, grab), null);
});

test("dragging keeps the area on the page and usable", () => {
  const moved = dragged(square, { kind: "body" }, 0.9, 0)!;
  assert.equal(moved.topRight.x, 1, "stopped at the page's edge");
  assert.ok(Math.abs(moved.topLeft.x - 0.6) < 1e-9);
  const corner = dragged(square, { kind: "corner", index: 1 }, 0.05, -0.05)!;
  assert.deepEqual(corner.topRight, { x: 0.65, y: 0.15000000000000002 });
  assert.equal(dragged(square, { kind: "corner", index: 0 }, 0.5, 0.4), null, "folded over");
  const edge = dragged(square, { kind: "edge", index: 3 }, -0.1, 0)!;
  assert.ok(Math.abs(edge.topLeft.x - 0.1) < 1e-9 && Math.abs(edge.bottomLeft.x - 0.1) < 1e-9);
});

test("usable and drawn areas", () => {
  assert.ok(isUsable(square));
  assert.ok(!isUsable(rectQuad({ x: 0.2, y: 0.2 }, { x: 0.21, y: 0.5 })));
  assert.ok(!isUsable(quadOf([{ x: 0.1, y: 0.1 }, { x: 0.3, y: 0.3 }, { x: 0.3, y: 0.1 }, { x: 0.1, y: 0.3 }])));
  assert.ok(!isBigEnough(rectQuad({ x: 0.2, y: 0.2 }, { x: 0.205, y: 0.21 })), "a click");
  assert.deepEqual(rectQuad({ x: 0.5, y: 1.2 }, { x: 0.3, y: 0.4 }).bottomRight, { x: 0.5, y: 1 });
});

test("turning around the middle, snapped upright and in half degrees", () => {
  const s = { w: 1000, h: 2000 };
  const box = rectQuad({ x: 0.3, y: 0.3 }, { x: 0.5, y: 0.4 });
  // The pointer goes round the middle (400, 700 px) by 10°.
  const c = { x: 400, y: 700 };
  const at = (deg: number) => ({ x: (c.x + 300 * Math.cos(deg * Math.PI / 180)) / s.w, y: (c.y + 300 * Math.sin(deg * Math.PI / 180)) / s.h });
  const free = turned(box, at(0), at(10.3), s, false)!;
  assert.ok(Math.abs(quadAngle(free.quad, s) - 10.3) < 1e-6);
  assert.equal(free.guide, null);
  const half = turned(box, at(0), at(10.3), s, true)!;
  assert.ok(Math.abs(quadAngle(half.quad, s) - 10.5) < 1e-6);
  const upright = turned(box, at(0), at(0.8), s, true)!;
  assert.ok(Math.abs(quadAngle(upright.quad, s)) < 1e-6);
  assert.ok(upright.guide);
  // Turned off the page: no.
  assert.equal(turned(rectQuad({ x: 0, y: 0 }, { x: 0.5, y: 0.1 }), at(0), at(30), s, false), null);
});

test("a corner dragged with Shift keeps the area a rectangle", () => {
  const s = { w: 1000, h: 1000 };
  const right = (q: Quad) => {
    const p = points(q);
    return p.every((a, i) => {
      const b = p[(i + 1) % 4], c = p[(i + 3) % 4];
      return Math.abs((b.x - a.x) * (c.x - a.x) + (b.y - a.y) * (c.y - a.y)) < 1e-9;
    });
  };
  // A slightly crooked area: the bottom-right corner dragged near upright gives an upright rectangle.
  const crooked = quadOf([{ x: 0.2, y: 0.2 }, { x: 0.6, y: 0.21 }, { x: 0.61, y: 0.5 }, { x: 0.2, y: 0.5 }]);
  const upright = snappedCorner(crooked, 2, { x: 0.62, y: 0.52 }, s)!;
  assert.ok(right(upright.quad));
  assert.ok(Math.abs(quadAngle(upright.quad, s)) < 1e-9);
  assert.deepEqual(upright.quad.topLeft, { x: 0.2, y: 0.2 }, "the opposite corner stays");
  assert.ok(Math.abs(upright.quad.bottomRight.x - 0.62) < 1e-9 && Math.abs(upright.quad.bottomRight.y - 0.52) < 1e-9);
  assert.equal(upright.guide.length, 2);
  // A clearly turned area keeps its own turn when the pointer follows it.
  const box = rectQuad({ x: 0.3, y: 0.3 }, { x: 0.6, y: 0.5 });
  const c = { x: 450, y: 400 };
  const tilted = turned(box, { x: 0.6, y: 0.4 }, { x: (c.x + 150 * Math.cos(Math.PI / 9)) / 1000, y: (c.y + 150 * Math.sin(Math.PI / 9)) / 1000 }, s, false)!.quad;
  const along = snappedCorner(tilted, 2, tilted.bottomRight, s)!;
  assert.ok(right(along.quad));
  assert.ok(Math.abs(quadAngle(along.quad, s) - 20) < 1e-6, String(quadAngle(along.quad, s)));
  // Off the page: no.
  assert.equal(snappedCorner(crooked, 2, { x: 1.2, y: 0.5 }, s), null);
});

test("without handles only the inside is the area", () => {
  assert.deepEqual(partAt({ x: 0.4, y: 0.3 }, square, { w: 0, h: 0 }), { kind: "body" });
  assert.equal(partAt({ x: 0.4, y: 0.7 }, square, { w: 0, h: 0 }), null, "a click elsewhere on the page");
  assert.equal(partAt({ x: 0.2, y: 0.2 }, square, { w: 0, h: 0 })?.kind, "body", "on its corner");
});

test("an edge pushed in or out keeps the shape and its angles", () => {
  const s = { w: 1000, h: 2000 };
  const near = (a: number, b: number) => Math.abs(a - b) < 1e-9;
  // A sideways drag on the top edge does nothing; only the part along its normal counts.
  const up = pushed(square, 0, 0.1, -0.05, s)!;
  assert.ok(near(up.topLeft.x, 0.2) && near(up.topRight.x, 0.6) && near(up.topLeft.y, 0.15) && near(up.topRight.y, 0.15));
  assert.deepEqual(up.bottomLeft, square.bottomLeft, "the opposite edge stays");
  // A turned rectangle (30°) stays a rectangle with the same angle, its opposite edge put.
  const c = { x: 500, y: 1000 }, a = (30 * Math.PI) / 180;
  const corner = (i: number, j: number) => ({ x: (c.x + i * 150 * Math.cos(a) - j * 100 * Math.sin(a)) / s.w, y: (c.y + i * 150 * Math.sin(a) + j * 100 * Math.cos(a)) / s.h });
  const tilted = quadOf([corner(-1, -1), corner(1, -1), corner(1, 1), corner(-1, 1)]);
  const out = pushed(tilted, 1, 0.02, 0, s)!;
  assert.ok(Math.abs(quadAngle(out, s) - 30) < 1e-6);
  const px = (p: { x: number; y: number }) => ({ x: p.x * s.w, y: p.y * s.h });
  const [p0, p1, p2, p3] = points(out).map(px);
  const dot = (a: { x: number; y: number }, b: { x: number; y: number }, o: { x: number; y: number }) => (a.x - o.x) * (b.x - o.x) + (a.y - o.y) * (b.y - o.y);
  assert.ok(Math.abs(dot(p0, p2, p1)) < 1e-6 && Math.abs(dot(p1, p3, p2)) < 1e-6, "right angles kept");
  assert.deepEqual(out.topLeft, tilted.topLeft);
  assert.deepEqual(out.bottomLeft, tilted.bottomLeft);
  // Moved by the drag's part along the normal: 20 px · cos 30°.
  assert.ok(Math.abs(Math.hypot(p1.x - px(tilted.topRight).x, p1.y - px(tilted.topRight).y) - 20 * Math.cos(a)) < 1e-6);
  // A trapezoid keeps its slanted sides' angles: the corners slide along them.
  const trap = quadOf([{ x: 0.3, y: 0.2 }, { x: 0.5, y: 0.2 }, { x: 0.6, y: 0.4 }, { x: 0.2, y: 0.4 }]);
  const taller = pushed(trap, 0, 0, -0.05, s)!;
  assert.ok(near(taller.topLeft.y, 0.15) && near(taller.topRight.y, 0.15));
  const slope = (a: { x: number; y: number }, b: { x: number; y: number }) => ((b.y - a.y) * s.h) / ((b.x - a.x) * s.w);
  assert.ok(Math.abs(slope(taller.bottomLeft, taller.topLeft) - slope(trap.bottomLeft, trap.topLeft)) < 1e-9);
  assert.ok(Math.abs(slope(taller.bottomRight, taller.topRight) - slope(trap.bottomRight, trap.topRight)) < 1e-9);
  // Stopped at the page's edge; pushed through the opposite edge: no.
  assert.ok(near(pushed(square, 1, 0.9, 0, s)!.topRight.x, 1));
  assert.equal(pushed(square, 1, -0.5, 0, s), null);
  // With ⌥ an edge skews: dragged moves it freely.
  const skewed = dragged(square, { kind: "edge", index: 0 }, 0.1, 0)!;
  assert.ok(near(skewed.topLeft.x, 0.3) && near(skewed.bottomLeft.x, 0.2));
});
