import assert from "node:assert/strict";
import { test } from "node:test";
import { pictureScale, spread } from "../src/lib/stacking.ts";

test("few items are all kept", () => {
  assert.deepEqual(spread([1, 2, 3], 3), [1, 2, 3]);
  assert.deepEqual(spread([], 5), []);
});

test("many are spread evenly, with the first and the last, none twice", () => {
  const some = spread(Array.from({ length: 204 }, (_, i) => i), 60);
  assert.equal(some.length, 60);
  assert.equal(some[0], 0);
  assert.equal(some[59], 203);
  assert.equal(new Set(some).size, 60);
  assert.ok(some.every((n, i) => i === 0 || (n - some[i - 1] >= 3 && n - some[i - 1] <= 4)));
});

test("the picture is made smaller, never larger", () => {
  assert.equal(pictureScale(1000, 2000), 1);
  assert.equal(pictureScale(2400, 4800), 0.5);
});
