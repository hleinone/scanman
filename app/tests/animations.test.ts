import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { test } from "node:test";

// Without a stated start, WebKit takes the one an element had when its style last changed: the
// spinner of a page being selected then jumped on every turn.
test("every animation says where it starts and ends", () => {
  const src = new URL("../src/", import.meta.url);
  const files = (readdirSync(src, { recursive: true }) as string[]).filter((f) => /\.(css|svelte)$/.test(f));
  let found = 0;
  for (const file of files) {
    for (const [, name, body] of readFileSync(new URL(file, src), "utf8").matchAll(/@keyframes\s+(\S+)\s*\{((?:[^{}]*\{[^{}]*\})*)/g)) {
      found++;
      assert.match(body, /\bfrom\b|(^|[\s,}])0%/, `${name} in ${file}: no start`);
      assert.match(body, /\bto\b|100%/, `${name} in ${file}: no end`);
    }
  }
  assert.ok(found >= 4);
});
