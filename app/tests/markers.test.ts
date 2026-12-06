import { test } from "node:test";
import assert from "node:assert/strict";
import { EditorState } from "@codemirror/state";
import { markerLineOf, pageAtLine, pageMarkers, pageOfMarkerLine } from "../src/lib/markers.ts";

const M = "";
const TEXT = `Hyvä Liisa,\n\nkiitos.\n${M}2\n\nTerveisin\n${M}3\nAino`;

test("marker lines and the page each line is in", () => {
  const lines = TEXT.split("\n");
  assert.equal(pageOfMarkerLine(`${M}12`), 12);
  assert.equal(pageOfMarkerLine("12"), null);
  assert.deepEqual(lines.map((_, i) => pageAtLine(lines, i)), [1, 1, 1, 2, 2, 2, 3, 3]);
  assert.equal(markerLineOf(lines, 1), 0);
  assert.equal(markerLineOf(lines, 3), 6);
  assert.equal(markerLineOf(lines, 4), null);
});

test("a marker line can't be typed into or deleted, around it can", () => {
  const state = EditorState.create({ doc: TEXT, extensions: pageMarkers((n) => `— Page ${n} —`, "") });
  const marker = state.doc.line(4);
  const after = (from: number, to: number, insert = "") => state.update({ changes: { from, to, insert } }).state.doc.toString();
  assert.equal(after(marker.from, marker.from, "x"), TEXT, "typing before the marker");
  assert.equal(after(marker.from + 1, marker.from + 1, "x"), TEXT, "typing inside it");
  assert.equal(after(marker.to, marker.to + 1), TEXT, "deleting its line break");
  assert.equal(after(marker.from - 1, marker.from), TEXT, "deleting the line break before it");
  assert.equal(after(marker.from - 1, marker.from - 1, "!"), TEXT.replace("kiitos.", "kiitos.!"), "typing at the end of the line before");
  assert.equal(after(marker.to + 1, marker.to + 1, "x"), TEXT.replace(`${M}2\n`, `${M}2\nx`), "typing on the line after");
  assert.equal(after(0, state.doc.length, "Uusi"), TEXT.replace(/^[^]*/, "").length ? after(0, state.doc.length, "Uusi") : "");
});
