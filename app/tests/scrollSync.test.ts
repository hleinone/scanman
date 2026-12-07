import { test } from "node:test";
import assert from "node:assert/strict";
import { follow, rateLimited, readingLine, scanY, scrolledTo } from "../src/lib/scrollSync.ts";

test("the reading line slides to the edges at the ends", () => {
  assert.equal(readingLine(0, 3000, 600), 0);
  assert.equal(readingLine(2400, 3000, 600), 1);
  assert.equal(readingLine(1200, 3000, 600), 1 / 3);
  assert.equal(readingLine(0, 500, 600), 1 / 3, "a text that fits");
});

test("the scan never moves faster than the cap", () => {
  // An image line: 10 pixels of text cover half the page.
  const xs = [0, 100, 110, 200], ys = [0, 0.2, 0.7, 1];
  const out = rateLimited(xs, ys);
  assert.equal(out[0], 0);
  assert.ok(Math.abs(out[3] - 1) < 1e-9);
  const limit = 3.5 / 200;
  for (let i = 0; i < 3; i++) {
    assert.ok(out[i + 1] >= out[i]);
    assert.ok(out[i + 1] - out[i] <= (xs[i + 1] - xs[i]) * limit + 1e-9, `part ${i}`);
  }
});

test("between knots in proportion, never going back", () => {
  const knots = [{ x: 0, y: 0 }, { x: 100, y: 0.4 }, { x: 200, y: 0.3 }, { x: 300, y: 1 }];
  assert.equal(scanY(knots, -5), 0);
  assert.ok(Math.abs(scanY(knots, 50) - 0.2) < 1e-9);
  assert.ok(Math.abs(scanY(knots, 150) - 0.4) < 1e-9, "the lower place counts as the one before");
  assert.equal(scanY(knots, 400), 1);
});

test("the reading line's page and its place on the scan", () => {
  const places = [
    { line: 0, page: 1, marker: false, y: 0.1 },
    { line: 3, page: 1, marker: false, y: 0.5 },
    { line: 6, page: 2, marker: true, y: 0 },
    { line: 7, page: 2, marker: false, y: 0.2 },
  ];
  const top = (line: number) => line * 20;
  assert.deepEqual(follow(places, top, 0, 200), { page: 1, y: 0 }, "scrolled to the top: the page's top");
  assert.equal(follow(places, top, 60, 200)!.y, 0.5);
  assert.deepEqual(follow(places, top, 120, 200), { page: 2, y: 0 });
  assert.equal(follow(places, top, 200, 200)!.y, 1);
  assert.equal(follow([], top, 0, 200), null);
});

test("the scrolled text shows pages only the way it's scrolled", () => {
  assert.equal(scrolledTo(3, 4, 40), 4, "down on to the next page");
  assert.equal(scrolledTo(3, 2, 40), 3, "down never back to an earlier one");
  assert.equal(scrolledTo(3, 2, -40), 2, "up back to the one before");
  assert.equal(scrolledTo(3, 5, -40), 3, "up never on to a later one");
  assert.equal(scrolledTo(3, 2, 1), 3, "text flowing again, not scrolled");
  assert.equal(scrolledTo(3, 3, -40), 3);
  assert.equal(scrolledTo(0, 2, 0), 2, "nothing shown yet");
});
