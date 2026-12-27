import assert from "node:assert/strict";
import { test } from "node:test";
import { failureGroups } from "../src/lib/aiRun.ts";

test("failed pages by their message, the most common first", () => {
  const fail = (number: number, code: "aiOverloaded" | "aiTooLong") => ({ page: `p${number}`, error: { code, page: number, detail: "" } });
  const groups = failureGroups([fail(2, "aiTooLong"), fail(3, "aiOverloaded"), fail(9, "aiOverloaded")], (e) => e.code);
  assert.deepEqual(groups.map((g) => [g.message, g.pages.map((p) => p.number)]), [["aiOverloaded", [3, 9]], ["aiTooLong", [2]]]);
});
