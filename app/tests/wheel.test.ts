// node --test tests/  (Node strips the types itself)
import { test } from "node:test";
import assert from "node:assert/strict";
import { NOTCH_ZOOM, WheelSorter, wheelNotches } from "../src/lib/wheel.ts";

const event = (o: Partial<Parameters<typeof wheelNotches>[0]>) =>
  ({ deltaX: 0, deltaY: 0, deltaMode: 0, ctrlKey: false, metaKey: false, ...o });

test("a mouse wheel notch zooms, away from the user in", () => {
  const s = new WheelSorter();
  // WebKit: one notch away is deltaY −4 (accelerated more later), wheelDeltaY 120.
  assert.deepEqual(s.action(event({ deltaY: -4, wheelDeltaY: 120 }), 0), { kind: "zoom", factor: NOTCH_ZOOM });
  assert.deepEqual(s.action(event({ deltaY: 8, wheelDeltaY: -240 }), 10), { kind: "zoom", factor: NOTCH_ZOOM ** -2 });
  // Line mode (Firefox): three lines a notch.
  assert.deepEqual(s.action(event({ deltaY: -3, deltaMode: 1 }), 20), { kind: "zoom", factor: NOTCH_ZOOM });
  // Without wheelDeltaY: a whole, sizeable vertical delta.
  assert.deepEqual(s.action(event({ deltaY: 100 }), 30), { kind: "zoom", factor: 1 / NOTCH_ZOOM });
  // A fast spin counts at most four notches.
  assert.deepEqual(s.action(event({ deltaY: -40, wheelDeltaY: 1200 }), 40), { kind: "zoom", factor: NOTCH_ZOOM ** 4 });
});

test("a trackpad's two-finger scroll pans", () => {
  const s = new WheelSorter();
  assert.deepEqual(s.action(event({ deltaX: 3, deltaY: 7, wheelDeltaY: -21 }), 0), { kind: "pan", dx: -3, dy: -7 });
  assert.deepEqual(s.action(event({ deltaY: 2.5 }), 10), { kind: "pan", dx: -0, dy: -2.5 });
});

test("a notch-like event in the middle of a trackpad gesture still pans", () => {
  const s = new WheelSorter();
  s.action(event({ deltaY: 13, wheelDeltaY: -39 }), 0);
  // deltaY 40 gives wheelDeltaY −120, which looks like a notch.
  assert.equal(s.action(event({ deltaY: 40, wheelDeltaY: -120 }), 100).kind, "pan");
  // Once the gesture is over, a notch zooms again.
  assert.equal(s.action(event({ deltaY: -4, wheelDeltaY: 120 }), 1000).kind, "zoom");
});

test("a pinch zooms smoothly", () => {
  const s = new WheelSorter();
  const a = s.action(event({ deltaY: -10, ctrlKey: true, wheelDeltaY: 30 }), 0);
  assert.equal(a.kind, "zoom");
  assert.ok(a.kind === "zoom" && Math.abs(a.factor - Math.exp(0.1)) < 1e-12);
});
