import { test } from "node:test";
import assert from "node:assert/strict";
import { emphasis, figureIdInLine, headingLevel, styles } from "../src/lib/markdownStyle.ts";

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

/** The line with its emphasis shown: `kind[text]`, marks as `·`. */
function shown(line: string): string {
  const spans = emphasis(line).filter((e) => e.kind !== "mark").map((e) => `${e.kind}[${line.slice(e.from, e.to)}]`);
  return spans.sort().join(" ");
}

test("emphasis by CommonMark's rules", () => {
  assert.equal(shown("Tämä on *tärkeä* ja _tämäkin_."), "em[tämäkin] em[tärkeä]");
  assert.equal(shown("**Lihava** ja __myös__"), "strong[Lihava] strong[myös]");
  assert.equal(shown("***molemmat***"), "em[**molemmat**] strong[molemmat]");
  assert.equal(shown("**lihava *ja kursiivi* sisällä**"), "em[ja kursiivi] strong[lihava *ja kursiivi* sisällä]");
  assert.equal(shown("<u>alleviivattu</u> ja ~~yliviivattu~~"), "strike[yliviivattu] underline[alleviivattu]");
  assert.equal(shown("sa*na*t keskellä"), "em[na]", "* works inside a word");
  // Not emphasis.
  assert.equal(shown("2 * 3 = 6 ja 4 * 5"), "");
  assert.equal(shown("muuttuja snake_case_nimi"), "", "_ doesn't inside a word");
  assert.equal(shown("yksi * tähti"), "");
  assert.equal(shown("* lista"), "");
  assert.equal(shown("\\*ei\\*"), "");
  assert.equal(shown("** väli **"), "");
});

test("emphasis among the other styles: not in code or links, inside headings", () => {
  const text = "## Otsikko *kursiivi*\n`*koodi*` ja [linkki](https://example.com/a_b_c) ja *sana*";
  const all = styles(text).map((s) => `${s.kind}:${text.slice(s.from, s.to)}`);
  assert.deepEqual(all.filter((s) => s.startsWith("em")), ["em:kursiivi", "em:sana"]);
  assert.ok(all.includes("heading:## Otsikko *kursiivi*"));
  assert.ok(all.includes("mark:##"));
});
