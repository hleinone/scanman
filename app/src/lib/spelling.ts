// Spelling in the editor: the words of the text (not image tags, page markers, code or link
// targets), checked by the application's spelling helper shortly after typing stops, and the
// unknown ones underlined. What's shown is checked first, then the rest, so the unknown words
// can be counted and gone through (Next Unknown Word) over the whole text. Words broken over
// two lines ("kirjoit-" + "tamme") are checked joined, and with their hyphen.
import { RangeSetBuilder, StateEffect, type Extension } from "@codemirror/state";
import { Decoration, EditorView, ViewPlugin, type DecorationSet, type ViewUpdate } from "@codemirror/view";
import { styles } from "./markdownStyle";
import { nextAfter, wordsIn, type WordAt } from "./spellingWords";

export type { WordAt };

/** Where the editor asks: the unknown words among `words`, or null if there's no spelling for
 * the text's language (or it couldn't be checked). */
export interface SpellSource { check(words: string[]): Promise<string[] | null> }

/** Spelling for one text: checking, and what the menu on a misspelled word does. */
export interface Speller extends SpellSource {
  suggest(word: string): Promise<string[]>;
  /** Learn Word: spelled right in this language from now on. */
  learn(word: string): Promise<void>;
  /** Ignore: spelled right in this set. */
  ignore(word: string): Promise<void>;
}

/** The words to check again (after Learn Word or Ignore); none: all of them. */
export const forgetSpelling = StateEffect.define<string[] | null>();

const CHECK_AFTER_MS = 400;
/** How far outside what's shown words are checked first, in characters. */
const MARGIN = 3000;

const misspelled = Decoration.mark({ class: "cm-misspelled" });

class Checker {
  decorations: DecorationSet = Decoration.none;
  /** Spelled right (true) or not, by form. */
  known = new Map<string, boolean>();
  words: WordAt[] = [];
  timer: ReturnType<typeof setTimeout> | undefined;
  /** The word being typed: not marked until the cursor leaves it. */
  typing: number | null = null;
  off = false;
  destroyed = false;

  readonly view: EditorView;
  readonly source: SpellSource;
  readonly oncount: (count: number) => void;
  lastCount = -1;

  constructor(view: EditorView, source: SpellSource, oncount: (count: number) => void) {
    this.view = view;
    this.source = source;
    this.oncount = oncount;
    this.schedule(0);
  }

  update(u: ViewUpdate) {
    for (const tr of u.transactions) {
      for (const e of tr.effects) {
        if (!e.is(forgetSpelling)) continue;
        if (e.value) e.value.forEach((w) => this.known.delete(w));
        else this.known.clear();
        this.off = false;
        this.schedule(0);
      }
    }
    if (u.docChanged) {
      this.decorations = this.decorations.map(u.changes);
      this.typing = u.state.selection.main.head;
      this.schedule(CHECK_AFTER_MS);
    } else if (u.viewportChanged) {
      this.schedule(CHECK_AFTER_MS);
    } else if (u.selectionSet && this.typing !== null) {
      const head = u.state.selection.main.head;
      const word = this.words.find((w) => w.from <= this.typing! && this.typing! <= w.to);
      if (!word || head < word.from || head > word.to) {
        this.typing = null;
        this.build(false);
      }
    }
  }

  schedule(ms: number) {
    clearTimeout(this.timer);
    this.timer = setTimeout(() => void this.run(), ms);
  }

  async run() {
    if (this.destroyed || this.off) return;
    const { state } = this.view;
    const ranges = this.view.visibleRanges;
    const from = Math.max((ranges[0]?.from ?? 0) - MARGIN, 0);
    const to = Math.min((ranges[ranges.length - 1]?.to ?? 0) + MARGIN, state.doc.length);
    const text = state.doc.toString();
    const skipped = styles(text).filter((s) => s.kind === "dim" || s.kind === "missing");
    this.words = wordsIn(text, skipped, 0, text.length);
    // What's shown first, then the rest.
    const shown = this.words.filter((w) => w.to >= from && w.from <= to);
    for (const part of [shown, this.words]) {
      const asked = [...new Set(part.flatMap((w) => w.forms))].filter((f) => !this.known.has(f));
      if (!asked.length) continue;
      const unknown = await this.source.check(asked);
      if (this.destroyed) return;
      if (unknown === null) {
        // No spelling for this language: nothing is marked until asked again.
        this.off = true;
        this.decorations = Decoration.none;
        this.count(0);
        this.view.dispatch({});
        return;
      }
      const wrong = new Set(unknown);
      for (const f of asked) this.known.set(f, !wrong.has(f));
      if (state !== this.view.state) {
        // Typed meanwhile: check what's there now.
        this.schedule(CHECK_AFTER_MS);
        return;
      }
      if (part === shown) this.build();
    }
    this.build();
  }

  count(n: number) {
    if (n === this.lastCount) return;
    this.lastCount = n;
    this.oncount(n);
  }

  /** The unknown words in the text's order, not the one being typed. */
  unknown(): WordAt[] {
    return this.words.filter((w) => this.isWrong(w) &&
      !(this.typing !== null && w.from <= this.typing && this.typing <= (w.rest?.to ?? w.to)));
  }

  isWrong(w: WordAt): boolean {
    return w.forms.every((f) => this.known.get(f) === false);
  }

  /** Marks the unknown words; `dispatch`: outside an update, so the view is told. */
  build(dispatch = true) {
    const builder = new RangeSetBuilder<Decoration>();
    const marks: { from: number; to: number }[] = [];
    const unknown = this.unknown();
    for (const w of unknown) {
      marks.push({ from: w.from, to: w.to });
      if (w.rest) marks.push(w.rest);
    }
    this.count(unknown.length);
    marks.sort((a, b) => a.from - b.from);
    for (const m of marks) builder.add(m.from, m.to, misspelled);
    this.decorations = builder.finish();
    if (dispatch) this.view.dispatch({});
  }

  /** The misspelled word at `pos`, if any. */
  wordAt(pos: number): WordAt | null {
    return this.words.find((w) => this.isWrong(w) &&
      ((w.from <= pos && pos <= w.to) || (w.rest && w.rest.from <= pos && pos <= w.rest.to))) ?? null;
  }

  destroy() {
    this.destroyed = true;
    clearTimeout(this.timer);
  }
}

/** Spelling for an editor, a way to find the misspelled word at a place in it, and the next
 * one after the selection. `oncount`: how many words are unknown, when that changes. */
export function spellChecking(source: SpellSource, oncount: (count: number) => void = () => {}): {
  extension: Extension;
  wordAt: (view: EditorView, pos: number) => WordAt | null;
  next: (view: EditorView) => WordAt | null;
} {
  const plugin = ViewPlugin.define((view) => new Checker(view, source, oncount), { decorations: (c) => c.decorations });
  return {
    extension: [
      plugin,
      EditorView.baseTheme({
        ".cm-misspelled": { textDecoration: "underline wavy var(--error)", textDecorationSkipInk: "none", textUnderlineOffset: "3px" },
      }),
    ],
    wordAt: (view, pos) => view.plugin(plugin)?.wordAt(pos) ?? null,
    next: (view) => {
      return nextAfter(view.plugin(plugin)?.unknown() ?? [], view.state.selection.main.to);
    },
  };
}
