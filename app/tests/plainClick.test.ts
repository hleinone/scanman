import { test } from "node:test";
import assert from "node:assert/strict";
import { EditorSelection } from "@codemirror/state";
import { pressed } from "../src/lib/plainClick.ts";

test("a press selects only once dragged", () => {
  const forward = EditorSelection.single(4, 9), backward = EditorSelection.single(9, 4);
  assert.ok(pressed(forward, false).eq(EditorSelection.single(4)), "a cursor where the press began");
  assert.ok(pressed(backward, false).eq(EditorSelection.single(9)), "begun at the end, dragged back");
  assert.equal(pressed(forward, true), forward, "a drag selects");
  const cursor = EditorSelection.single(6);
  assert.equal(pressed(cursor, false), cursor, "a cursor stays as it is");
});
