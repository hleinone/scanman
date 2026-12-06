// The words of a text for spelling: not page markers or what `skipped` covers. Words broken
// over two lines ("kirjoit-" + "tamme") are checked joined, and with their hyphen.

/** Starts a page marker line (markers.ts). */
const MARKER_PREFIX = "";

/** A word of the text (UTF-16 offsets). A word broken over two lines has its second piece
 * in `rest`, and is spelled right if any of its `forms` is. */
export interface WordAt { from: number; to: number; forms: string[]; rest?: { from: number; to: number } }

const WORD = /[\p{L}\p{M}]+(?:['’-][\p{L}\p{M}]+)*/gu;
const HYPHENS = ["-", "¬", "­"];

/** The words in the lines between `from` and `to` (whole lines), outside `skipped` (image
 * tags, code, link targets: markdownStyle's dimmed ranges). */
export function wordsIn(text: string, skipped: { from: number; to: number }[], from = 0, to = text.length): WordAt[] {
  const isSkipped = (a: number, b: number) => skipped.some((s) => s.from < b && a < s.to);
  const out: WordAt[] = [];
  let carried: { from: number; to: number; head: string } | null = null;
  let offset = 0;
  for (const line of text.split("\n")) {
    const lineFrom = offset;
    offset += line.length + 1;
    if (offset <= from) continue;
    if (lineFrom > to && !carried) break;
    if (line.startsWith(MARKER_PREFIX)) continue; // a word goes on over a page marker
    const found: { from: number; to: number; word: string }[] = [];
    for (const m of line.matchAll(WORD)) {
      const a = lineFrom + m.index!, b = a + m[0].length;
      if (!isSkipped(a, b)) found.push({ from: a, to: b, word: m[0] });
    }
    if (carried) {
      const first = found[0];
      const start = line.length - line.trimStart().length;
      const head = carried;
      carried = null;
      if (first && first.from === lineFrom + start && first.word[0] !== first.word[0].toUpperCase()) {
        found.shift();
        out.push({ from: head.from, to: head.to, rest: { from: first.from, to: first.to },
          forms: [head.head + first.word, `${head.head}-${first.word}`] });
      } else {
        out.push({ from: head.from, to: head.to, forms: [head.head] });
      }
      if (lineFrom > to) break;
    }
    const last = found[found.length - 1];
    if (last && HYPHENS.includes(line[last.to - lineFrom] ?? "") && last.to - lineFrom + 1 === line.trimEnd().length) {
      found.pop();
      carried = { from: last.from, to: last.to, head: last.word };
    }
    for (const w of found) out.push({ from: w.from, to: w.to, forms: [w.word] });
  }
  if (carried) out.push({ from: carried.from, to: carried.to, forms: [carried.head] });
  // Single letters aren't checked.
  return out.filter((w) => w.forms[0].length > 1);
}

/** Next Unknown Word: the first of `unknown` (in the text's order) starting at or after `pos`,
 * or past the last one, the first again. */
export function nextAfter(unknown: WordAt[], pos: number): WordAt | null {
  return unknown.find((w) => w.from >= pos) ?? unknown[0] ?? null;
}
