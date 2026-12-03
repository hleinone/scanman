import type { EditorView } from "@codemirror/view";
import type { Diagnostic } from "@codemirror/lint";
import { syntaxTree } from "@codemirror/language";

// Words: letters, with inner hyphens and apostrophes ("vaihe-rikas", "rock'n'roll").
const WORD = /\p{L}+(?:['’-]\p{L}+)*/gu;
// Markdown nodes whose text is not prose.
const SKIP = new Set(["URL", "InlineCode", "FencedCode", "CodeBlock", "CodeText", "HTMLTag", "HTMLBlock", "LinkMark", "Autolink"]);

/** A CodeMirror lint source that asks `check` which words are misspelled, caching answers. */
export function spelling(check: (words: string[]) => Promise<string[]>) {
  const known = new Map<string, boolean>(); // word → spelled right
  return async (view: EditorView): Promise<Diagnostic[]> => {
    const { state } = view;
    const tree = syntaxTree(state);
    const found: { from: number; to: number; word: string }[] = [];
    const text = state.doc.toString();
    for (const m of text.matchAll(WORD)) {
      const from = m.index!;
      let skip = false;
      for (let n: ReturnType<typeof tree.resolveInner> | null = tree.resolveInner(from, 1); n; n = n.parent) {
        if (SKIP.has(n.name)) { skip = true; break; }
      }
      if (!skip) found.push({ from, to: from + m[0].length, word: m[0] });
    }
    const unknown = [...new Set(found.map((f) => f.word).filter((w) => !known.has(w)))];
    if (unknown.length) {
      const wrong = new Set(await check(unknown));
      for (const w of unknown) known.set(w, !wrong.has(w));
    }
    if (view.state.doc !== state.doc) return []; // typed meanwhile; the linter runs again
    return found
      .filter((f) => known.get(f.word) === false)
      .map((f) => ({ from: f.from, to: f.to, severity: "warning", message: `“${f.word}”: not in the Finnish dictionary` }));
  };
}
