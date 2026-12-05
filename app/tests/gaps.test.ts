import { test } from "node:test";
import assert from "node:assert/strict";
import { after, before, contextRange, count, find, replace, selection } from "../src/lib/gaps.ts";

const TEXT = "Hyvä ystävä,\nkiitos [?] kirjeestä ja [?].\nTerveisin [?] 😀 [?]";

test("gaps are found with their line and column", () => {
  const gaps = find(TEXT);
  assert.equal(count(TEXT), 4);
  assert.deepEqual(gaps.map((g) => [g.line, g.column]), [[1, 7], [1, 24], [2, 10], [2, 16]]);
  assert.equal(gaps[3].offset, 17, "an emoji is two UTF-16 units but one character");
});

test("next and previous go by position, also after a gap is filled", () => {
  const [first, second, third] = find(TEXT);
  assert.deepEqual(after(first, TEXT), second);
  assert.equal(before(first, TEXT), undefined);
  assert.deepEqual(before(third, TEXT), second);
  const filled = TEXT.replace("[?]", "pitkästä");
  assert.equal(after(first, filled)?.column, 29);
});

test("the context is edited in place and its mark selected", () => {
  assert.deepEqual(contextRange(0, 3), [0, 2]);
  assert.deepEqual(contextRange(2, 3), [1, 3]);
  const lines = TEXT.split("\n");
  const edited = replace([1, 3], lines, "kiitos pitkästä kirjeestä ja [?].\nTerveisin\nAino");
  assert.deepEqual(edited.lines, ["Hyvä ystävä,", "kiitos pitkästä kirjeestä ja [?].", "Terveisin", "Aino"]);
  assert.deepEqual(edited.range, [1, 4]);
  const gap = find(TEXT)[3];
  const [from, to] = selection(gap, lines, 1)!;
  assert.equal(lines.slice(1).join("\n").slice(from, to), "[?]");
  assert.equal(selection(gap, lines, 3), null);
});
