import { test } from "node:test";
import assert from "node:assert/strict";
import { EditorState } from "@codemirror/state";
import { SearchQuery } from "@codemirror/search";
import { searched } from "../src/lib/brokenWords.ts";

const M = "\uE000";

function found(text: string, search: string, options: Partial<{ wholeWord: boolean; caseSensitive: boolean }> = {}): string[] {
  const state = EditorState.create({ doc: text });
  const cursor = searched(new SearchQuery({ search, ...options })).getCursor(state);
  const out: string[] = [];
  for (let next = cursor.next(); !next.done; next = cursor.next()) out.push(state.sliceDoc(next.value.from, next.value.to));
  return out;
}

test("Find finds a word broken over two lines, and over a page marker", () => {
  assert.deepEqual(found("Kiitos kirjees-\ntä ja kirjeestä.", "kirjeestä"), ["kirjees-\ntä", "kirjeestä"]);
  assert.deepEqual(found(`kirjees-\n${M}2\ntä`, "Kirjeestä"), [`kirjees-\n${M}2\ntä`]);
  assert.deepEqual(found("kirjees-\ntä", "kirjeestä", { wholeWord: true }), ["kirjees-\ntä"]);
  // Not across a plain line break, and characters that mean something in a pattern are plain.
  assert.deepEqual(found("kirjees\ntä", "kirjeestä"), []);
  assert.deepEqual(found("a.b (c) [?]", "[?]"), ["[?]"]);
  assert.deepEqual(found("1.5 ja 105", "1.5"), ["1.5"]);
  // Replace's text taken as it is.
  assert.equal(searched(new SearchQuery({ search: "sana", replace: "$1 $&" })).replace, "$$1 $$&");
});
