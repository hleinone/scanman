// node --test tests/  (Node strips the types itself)
import { test } from "node:test";
import assert from "node:assert/strict";

// wheel.ts reads navigator.userAgent when loaded.
Object.defineProperty(globalThis, "navigator", { value: { userAgent: "Macintosh" }, configurable: true });
const { NOTCH_ZOOM, wheelAction, zoomKey } = await import("../src/lib/wheel.ts");

const event = (o: object) => ({ deltaX: 0, deltaY: 0, deltaMode: 0, ctrlKey: false, metaKey: false, ...o });

test("scrolling pans, a mouse wheel and a trackpad alike", () => {
  assert.deepEqual(wheelAction(event({ deltaY: -4, wheelDeltaY: 120 })), { kind: "pan", dx: -0, dy: 4 });
  assert.deepEqual(wheelAction(event({ deltaX: 3, deltaY: 7, wheelDeltaY: -21 })), { kind: "pan", dx: -3, dy: -7 });
  assert.deepEqual(wheelAction(event({ deltaY: 3, deltaMode: 1 })), { kind: "pan", dx: -0, dy: -48 });
});

test("with ⌘ a wheel notch zooms a step, away from the user in", () => {
  assert.equal(zoomKey, "⌘");
  assert.deepEqual(wheelAction(event({ metaKey: true, deltaY: -4, wheelDeltaY: 120 })), { kind: "zoom", factor: NOTCH_ZOOM });
  assert.deepEqual(wheelAction(event({ metaKey: true, deltaY: 8, wheelDeltaY: -240 })), { kind: "zoom", factor: NOTCH_ZOOM ** -2 });
  assert.deepEqual(wheelAction(event({ ctrlKey: true, deltaY: -3, deltaMode: 1 })), { kind: "zoom", factor: NOTCH_ZOOM });
  // A fast spin counts at most four notches.
  assert.deepEqual(wheelAction(event({ metaKey: true, deltaY: -40, wheelDeltaY: 1200 })), { kind: "zoom", factor: NOTCH_ZOOM ** 4 });
});

test("a pinch, or ⌘ with a trackpad, zooms smoothly", () => {
  const a = wheelAction(event({ ctrlKey: true, deltaY: -2.5, wheelDeltaY: 7 }));
  assert.ok(a.kind === "zoom" && Math.abs(a.factor - Math.exp(0.025)) < 1e-12);
  const b = wheelAction(event({ metaKey: true, deltaX: 1, deltaY: 10, wheelDeltaY: -30 }));
  assert.ok(b.kind === "zoom" && Math.abs(b.factor - Math.exp(-0.1)) < 1e-12);
});
