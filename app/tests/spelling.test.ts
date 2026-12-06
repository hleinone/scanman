import { test } from "node:test";
import assert from "node:assert/strict";
import { styles } from "../src/lib/markdownStyle.ts";
import { nextAfter, wordsIn as words } from "../src/lib/spellingWords.ts";

const skipped = (text: string) => styles(text).filter((s) => s.kind === "dim" || s.kind === "missing");
const wordsIn = (text: string, from?: number, to?: number) => words(text, skipped(text), from, to);
const forms = (text: string, from?: number, to?: number) => wordsIn(text, from, to).map((w) => w.forms.join("|"));

test("the words of the text, not tags, code or links", () => {
  assert.deepEqual(forms("# Kirje\n\nHyvä Liisa, kiitos `koodi` ja https://example.com/sivu.\n![Kartta](figure:ab3)\nAino-tädin kissa’n"), [
    "Kirje", "Hyvä", "Liisa", "kiitos", "ja", "Aino-tädin", "kissa’n",
  ]);
  // Single letters and numbers aren't words to check.
  assert.deepEqual(forms("a 1987 b on"), ["on"]);
});

test("a word broken over two lines is checked joined and with its hyphen", () => {
  const text = "Menimme linja-\nautolla kirjoit-\n2\ntamme Etelä-\nSuomeen";
  const words = wordsIn(text);
  assert.deepEqual(words.map((w) => w.forms.join("|")), [
    "Menimme", "linjaautolla|linja-autolla", "kirjoittamme|kirjoit-tamme", "Etelä", "Suomeen",
  ]);
  const broken = words[1];
  assert.equal(text.slice(broken.from, broken.to), "linja");
  assert.equal(text.slice(broken.rest!.from, broken.rest!.to), "autolla");
});

test("only the lines asked about", () => {
  const text = "yksi kaksi\nkolme neljä\nviisi kuusi";
  assert.deepEqual(forms(text, 12, 14), ["kolme", "neljä"]);
  // A word broken at the end of the range is still joined.
  assert.deepEqual(forms("alku\nkirjoit-\ntamme loppu", 5, 6), ["kirjoittamme|kirjoit-tamme"]);
});

test("the next unknown word after the selection, then from the start again", () => {
  const text = "Hyvä Lisa, kitos kortista ja tervesiä";
  const unknown = wordsIn(text).filter((w) => ["Lisa", "kitos", "tervesiä"].includes(w.forms[0]));
  const at = (pos: number) => { const w = nextAfter(unknown, pos); return w && text.slice(w.from, w.to); };
  assert.equal(at(0), "Lisa");
  assert.equal(at(text.indexOf("Lisa") + 4), "kitos", "past the selected word");
  assert.equal(at(text.indexOf("ja")), "tervesiä");
  assert.equal(at(text.length), "Lisa", "from the start again");
  assert.equal(nextAfter([], 0), null);
});
