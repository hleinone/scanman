import { test } from "node:test";
import assert from "node:assert/strict";
import {
  dragged, isBigEnough, isUsable, partAt, points, quadAngle, quadOf, rectQuad, snappedCorner, turned, type Quad,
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
