import { test } from "node:test";
import assert from "node:assert/strict";
import { dragged, isBigEnough, isUsable, partAt, quadOf, rectQuad } from "../src/lib/areaEditing.ts";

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
