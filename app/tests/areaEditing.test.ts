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
  // Mirrored (corners turning the other way): convex, but the application refuses it, so
  // the drag doesn't show it. This was the "That image area isn't there…" banner.
  const mirrored = quadOf([square.topRight, square.topLeft, square.bottomLeft, square.bottomRight]);
  assert.ok(!isUsable(mirrored));
  assert.equal(dragged(square, { kind: "edge", index: 0 }, 0, 0.5), null, "⌥ skewing the top edge past the bottom one");
  assert.equal(dragged(square, { kind: "corner", index: 0 }, 0.6, 0), null, "a corner past its neighbour");
  assert.ok(!isUsable(quadOf([{ x: 0.2, y: 0.2 }, { x: 1.0000001, y: 0.2 }, { x: 1, y: 0.5 }, { x: 0.2, y: 0.5 }])), "off the page");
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
  // Turned past the page's edge: still turned, its sides that would leave the page pulled in
  // (as the page area's are), still a rectangle on the page.
  const edge = rectQuad({ x: 0, y: 0 }, { x: 0.5, y: 0.1 });
  // Its middle is at 250, 100 px.
  const round = (deg: number) => ({ x: (250 + 300 * Math.cos(deg * Math.PI / 180)) / s.w, y: (100 + 300 * Math.sin(deg * Math.PI / 180)) / s.h });
  const pulled = turned(edge, round(0), round(30), s, false)!;
  assert.ok(pulled, "turned regardless");
  assert.ok(Math.abs(quadAngle(pulled.quad, s) - 30) < 1e-6);
  assert.ok(isUsable(pulled.quad));
  const px = points(pulled.quad).map((p) => ({ x: p.x * s.w, y: p.y * s.h }));
  const side = (i: number) => ({ x: px[(i + 1) % 4].x - px[i].x, y: px[(i + 1) % 4].y - px[i].y });
  assert.ok(Math.abs(side(0).x * side(1).x + side(0).y * side(1).y) < 1e-6 * Math.hypot(side(0).x, side(0).y) * Math.hypot(side(1).x, side(1).y), "a right angle");
  // With Shift, snapped as before.
  assert.ok(Math.abs(quadAngle(turned(edge, round(0), round(30.2), s, true)!.quad, s) - 30) < 1e-6);
  // Any other shape: shrunk around its middle, its shape kept.
  const odd = quadOf([{ x: 0, y: 0 }, { x: 0.4, y: 0.02 }, { x: 0.45, y: 0.12 }, { x: 0.02, y: 0.1 }]);
  const shrunk = turned(odd, round(0), round(40), s, false)!;
  assert.ok(isUsable(shrunk.quad));
});

test("a corner dragged with Shift sticks to a right angle, level and plumb", () => {
  const s = { w: 1000, h: 1000 };
  const near = (a: number, b: number, e = 1e-9) => Math.abs(a - b) < e;
  const reach = 8;
  // Neighbours of the bottom-right corner (2): top-right (0.6, 0.2) and bottom-left (0.2, 0.5).
  const q = quadOf([{ x: 0.2, y: 0.2 }, { x: 0.6, y: 0.2 }, { x: 0.65, y: 0.55 }, { x: 0.2, y: 0.5 }]);
  // Far from everything: where the pointer is, no guides.
  const free = snappedCorner(q, 2, { x: 0.66, y: 0.58 }, s, reach)!;
  assert.deepEqual(free.quad.bottomRight, { x: 0.66, y: 0.58 });
  assert.equal(free.guide.length, 0);
  // Level with the bottom-left corner: y sticks, x stays.
  const level = snappedCorner(q, 2, { x: 0.68, y: 0.505 }, s, reach)!;
  assert.ok(near(level.quad.bottomRight.y, 0.5) && near(level.quad.bottomRight.x, 0.68));
  assert.equal(level.guide.length, 1);
  // Plumb with the top-right corner.
  const plumb = snappedCorner(q, 2, { x: 0.605, y: 0.6 }, s, reach)!;
  assert.ok(near(plumb.quad.bottomRight.x, 0.6) && near(plumb.quad.bottomRight.y, 0.6));
  // Both: an upright corner, where the two lines meet.
  const both = snappedCorner(q, 2, { x: 0.604, y: 0.504 }, s, reach)!;
  assert.ok(near(both.quad.bottomRight.x, 0.6) && near(both.quad.bottomRight.y, 0.5));
  // The right angle (Thales): on the circle over the neighbours, the angle there is 90°.
  const crooked = quadOf([{ x: 0.2, y: 0.2 }, { x: 0.6, y: 0.3 }, { x: 0.7, y: 0.6 }, { x: 0.25, y: 0.5 }]);
  const cB = { x: 0.6, y: 0.3 }, cA = { x: 0.25, y: 0.5 };
  const m = { x: (cA.x + cB.x) / 2, y: (cA.y + cB.y) / 2 }, r = Math.hypot(cB.x - cA.x, cB.y - cA.y) / 2;
  const dir = { x: 0.6, y: 0.8 };
  const off = { x: m.x + dir.x * (r + 0.004), y: m.y + dir.y * (r + 0.004) };
  const right = snappedCorner(crooked, 2, off, s, reach)!;
  const c = right.quad.bottomRight;
  assert.ok(near((cB.x - c.x) * (cA.x - c.x) + (cB.y - c.y) * (cA.y - c.y), 0, 1e-12), "a right angle");
  assert.ok(near(c.x, m.x + dir.x * r) && near(c.y, m.y + dir.y * r), "the nearest point on the circle");
  assert.equal(right.guide.length, 2, "the right-angle mark");
  // The circle meets the line level with one neighbour where it's plumb with the other (and
  // at the neighbour itself): all three hold there, each with its guide.
  const meet = { x: m.x + Math.sqrt(r * r - (cA.y - m.y) ** 2), y: cA.y };
  assert.ok(near(meet.x, cB.x));
  const rl = snappedCorner(crooked, 2, { x: meet.x + 0.003, y: meet.y + 0.003 }, s, reach)!;
  assert.ok(near(rl.quad.bottomRight.x, meet.x) && near(rl.quad.bottomRight.y, meet.y));
  assert.equal(rl.guide.length, 4, "level, plumb and the right-angle mark");
  // Just beyond reach: no snap.
  const beyond = snappedCorner(q, 2, { x: 0.68, y: 0.509 }, s, reach)!;
  assert.deepEqual(beyond.quad.bottomRight, { x: 0.68, y: 0.509 });
  // Past the page's edge the corner stays on it, and still sticks.
  const out = snappedCorner(q, 2, { x: 1.2, y: 0.5 }, s, reach)!;
  assert.deepEqual(out.quad.bottomRight, { x: 1, y: 0.5 });
  assert.equal(out.guide.length, 1);
});

test("a Shift-dragged corner held on the page's edge sticks along it, wherever the pointer is", () => {
  const s = { w: 1000, h: 1000 };
  const near = (a: number, b: number, e = 1e-9) => Math.abs(a - b) < e;
  const reach = 8;
  const q = quadOf([{ x: 0, y: 0.25 }, { x: 0.5, y: 0.2 }, { x: 0.55, y: 0.6 }, { x: 0.05, y: 0.65 }]);
  // Left edge, the pointer far out: level with the top-right corner.
  const level = snappedCorner(q, 0, { x: -0.4, y: 0.205 }, s, reach)!;
  assert.ok(near(level.quad.topLeft.x, 0) && near(level.quad.topLeft.y, 0.2));
  assert.equal(level.guide.length, 1);
  // Left edge: where the right-angle circle crosses it.
  const right = snappedCorner(q, 0, { x: -0.4, y: 0.262 }, s, reach)!;
  const c = right.quad.topLeft, b = q.topRight, a = q.bottomLeft;
  const m = { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 }, r = Math.hypot(b.x - a.x, b.y - a.y) / 2;
  assert.ok(near(c.x, 0) && near(c.y, m.y - Math.sqrt(r * r - m.x * m.x)), JSON.stringify(c));
  assert.ok(near((b.x - c.x) * (a.x - c.x) + (b.y - c.y) * (a.y - c.y), 0, 1e-12), "a right angle");
  assert.equal(right.guide.length, 2, "the right-angle mark");
  // Nothing near along the edge: the corner just stays on it.
  const free = snappedCorner(q, 0, { x: -0.4, y: 0.23 }, s, reach)!;
  assert.deepEqual(free.quad.topLeft, { x: 0, y: 0.23 });
  assert.equal(free.guide.length, 0);
  // Top edge, the pointer well above the page: plumb with the bottom-right corner.
  const plumb = snappedCorner(q, 1, { x: 0.545, y: -0.4 }, s, reach)!;
  assert.ok(near(plumb.quad.topRight.x, 0.55) && near(plumb.quad.topRight.y, 0));
  assert.equal(plumb.guide.length, 1);
  // Bottom edge, the pointer well below: plumb with the top-left corner.
  const below = snappedCorner(q, 3, { x: 0.006, y: 1.5 }, s, reach)!;
  assert.ok(near(below.quad.bottomLeft.x, 0) && near(below.quad.bottomLeft.y, 1));
  assert.ok(below.guide.length >= 1);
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
