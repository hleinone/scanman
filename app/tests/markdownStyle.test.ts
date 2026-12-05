import { test } from "node:test";
import assert from "node:assert/strict";
import { figureIdInLine, headingLevel, styles } from "../src/lib/markdownStyle.ts";

test("line rules", () => {
  assert.equal(headingLevel("## Luku"), 2);
  assert.equal(headingLevel("#Luku"), null);
  assert.equal(headingLevel("####### Liikaa"), null);
  assert.equal(figureIdInLine("![Kartta](figure:ab3)"), "ab3");
  assert.equal(figureIdInLine("![Kartta](kuva.png)"), null);
  assert.equal(figureIdInLine("Teksti ![Kartta](figure:ab3)"), null);
});

test("headings, image tags, code and links are styled", () => {
  const text = "# Kirje\n\nKatso `koodi` ja https://example.com/x.\n![Kartta](figure:ab3)\n![Kuva](figure:zz9)\n```\n# ei otsikko\n```";
  const shown = (figures?: Set<string>) =>
    styles(text, figures).map((s) => `${s.kind}:${text.slice(s.from, s.to)}`);
  assert.deepEqual(shown(new Set(["ab3"])), [
    "heading:# Kirje", "mark:#",
    "dim:`koodi`", "dim:https://example.com/x.",
    "dim:![Kartta](figure:ab3)", "missing:![Kuva](figure:zz9)",
    "dim:```", "dim:# ei otsikko", "dim:```",
  ]);
  assert.ok(!shown().some((s) => s.startsWith("missing")), "without the areas known, tags are alike");
});

test("a tag with its area but the default caption asks for a caption; a missing area comes first", () => {
  const text = "![Kuva](figure:ab3)\n![ kuva ](figure:cd4)\n![Kartta](figure:ef5)\n![Kuva](figure:zz9)";
  const kinds = styles(text, new Set(["ab3", "cd4", "ef5"]), "Kuva").map((s) => s.kind);
  assert.deepEqual(kinds, ["uncaptioned", "uncaptioned", "dim", "missing"]);
});
