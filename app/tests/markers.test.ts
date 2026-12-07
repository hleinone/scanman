import { test } from "node:test";
import assert from "node:assert/strict";
import { EditorState } from "@codemirror/state";
import { markerLineOf, pageAt, pageAtLine, pageMarkers, pageOfMarkerLine, pageSections, setBreaks, withMarkers } from "../src/lib/markers.ts";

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

test("the document splits back into the pages' texts exactly", () => {
  assert.deepEqual(pageSections(TEXT, 3), ["Hyvä Liisa,\n\nkiitos.", "\nTerveisin", "Aino"]);
  assert.deepEqual(pageSections(`Eka\n${M}2\n\n${M}3\n`, 3), ["Eka", "", ""]);
  assert.equal(withMarkers(pageSections(TEXT, 3)), TEXT);
  // A marker of no page: its text stays with the page before it.
  assert.deepEqual(pageSections(`Eka\n${M}2\nToka\n${M}5\nviides`, 2), ["Eka", `Toka\n${M}5\nviides`]);
});

test("an edit over a marker stays within each page's section", () => {
  const state = EditorState.create({ doc: TEXT, extensions: pageMarkers((n) => `— Page ${n} —`, "") });
  const before = pageSections(TEXT, 3);
  // Selected from page 1 into page 2 and typed over: the marker stays, each page keeps its own.
  const from = TEXT.indexOf("kiitos"), to = TEXT.indexOf("Terveisin") + 3;
  const after = state.update({ changes: { from, to, insert: "Kiitos" } }).state.doc.toString();
  const sections = pageSections(after, 3);
  assert.equal(sections[0], "Hyvä Liisa,\n\nKiitos");
  assert.equal(sections[1], "veisin");
  assert.equal(sections[2], before[2]);
  // An empty page's section can be typed in.
  const empty = EditorState.create({ doc: `Eka\n${M}2\n\n${M}3\nKolmas`, extensions: pageMarkers((n) => `${n}`, "") });
  const at = empty.doc.line(3).from;
  assert.deepEqual(pageSections(empty.update({ changes: { from: at, insert: "Toka" } }).state.doc.toString(), 3), ["Eka", "Toka", "Kolmas"]);
});

test("the breaks are given to the markers and replaced", () => {
  let state = EditorState.create({ doc: TEXT, extensions: pageMarkers((n) => `${n}`, "", undefined, { words: () => ({ label: "", help: "" }), toggle: () => {} }) });
  state = state.update({ effects: setBreaks.of([{ continues: true, set: false }, { continues: false, set: true }]) }).state;
  assert.equal(state.doc.toString(), TEXT, "the text stays as it is");
});

test("the cursor's page, at every move and change", () => {
  let state = EditorState.create({ doc: TEXT });
  assert.equal(pageAt(state.doc, 0), 1);
  assert.equal(pageAt(state.doc, state.doc.line(5).from), 2);
  assert.equal(pageAt(state.doc, state.doc.length), 3);
  state = state.update({ selection: { anchor: state.doc.line(6).from } }).state;
  assert.equal(pageAt(state.doc, state.selection.main.head), 2, "on the line after a marker");
});
