// Find over words broken over two lines ("kirjoit-" + "tamme"), also where a page marker
// line comes between them, as spelling checks them (spellingWords.ts).
import { SearchQuery } from "@codemirror/search";

/** What may stand between two letters of a word broken over two lines: a hyphen at the
 * line's end, and a page marker line ("kirjoit-" + "tamme", maybe on the next page). */
const BROKEN = "(?:[-¬\u00AD]\\n(?:\uE000[^\\n]*\\n)?)?";

/** The query as searched: plain text found also where its words are broken over two lines,
 * as a regular expression (Replace's text taken as it is). A regular expression stays as typed. */
export function searched(q: SearchQuery): SearchQuery {
  if (q.regexp || !q.search || !/\p{L}\p{L}/u.test(q.search)) return q;
  const chars = [...q.search];
  const escape = (c: string) => c.replace(/[.*+?^${}()|[\]\\/]/g, "\\$&");
  let source = "";
  chars.forEach((c, i) => {
    source += escape(c);
    if (i + 1 < chars.length && /\p{L}/u.test(c) && /\p{L}/u.test(chars[i + 1])) source += BROKEN;
  });
  return new SearchQuery({ search: source, replace: q.replace.replace(/\$/g, "$$$$"), caseSensitive: q.caseSensitive,
    wholeWord: q.wholeWord, regexp: true });
}
