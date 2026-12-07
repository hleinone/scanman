// Page marker lines in the document text: a private-use character and the page's number
// (crates/scanman-core/src/document_text.rs), shown as a grey "— Page 4 —" with the break's
// toggle ("↪ continues" / "¶ break"), that can't be typed into or deleted: each change stays
// within a page's section. And where the cursor is, in which page's section.
import { EditorState, RangeSetBuilder, StateEffect, StateField, type Extension, type Text } from "@codemirror/state";
import { Decoration, EditorView, ViewPlugin, WidgetType, type DecorationSet, type ViewUpdate } from "@codemirror/view";
import type { PageBreak } from "./api";

export const MARKER_PREFIX = "";

/** The page number of a marker line, or null. */
export function pageOfMarkerLine(line: string): number | null {
  if (!line.startsWith(MARKER_PREFIX)) return null;
  const digits = line.slice(1).replace(/\D/g, "");
  return digits ? parseInt(digits, 10) : null;
}

/** The marker number of the section line `line` (0-based) is in: of the last marker line at
 * or before it, else 1 (the text before the first marker is page 1's). */
export function pageAtLine(lines: readonly string[], line: number): number {
  for (let i = Math.min(line, lines.length - 1); i >= 0; i--) {
    const page = pageOfMarkerLine(lines[i]);
    if (page !== null) return page;
  }
  return 1;
}

/** The line (0-based) where page `page`'s section starts: its marker line, 0 for page 1,
 * null when there's no marker for it. */
export function markerLineOf(lines: readonly string[], page: number): number | null {
  if (page <= 1) return 0;
  const i = lines.findIndex((l) => pageOfMarkerLine(l) === page);
  return i < 0 ? null : i;
}

/** The document text split back into its pages' texts, exactly (as the application's
 * `split_pages`): `[0]` is the text before the first marker, `[n - 1]` the text after marker
 * `n`; a marker of no page (past `count`) adds its text to the page before it. */
export function pageSections(text: string, count: number): string[] {
  const sections = new Map<number, string[]>([[0, []]]);
  let current = sections.get(0)!;
  for (const line of text.split("\n")) {
    const page = pageOfMarkerLine(line);
    if (page !== null && page >= 2 && page <= count) sections.set(page - 1, (current = []));
    else current.push(line);
  }
  return Array.from({ length: count }, (_, i) => (sections.get(i) ?? []).join("\n"));
}

/** The pages' texts as one document text (as the application's `line_by_line`): each after
 * its marker line, but the first. `pageSections`' other way. */
export function withMarkers(sections: readonly string[]): string {
  return sections.map((s, i) => (i === 0 ? s : `${MARKER_PREFIX}${i + 1}\n${s}`)).join("\n");
}

/** The marker lines' ranges, each with the line breaks around it: no change may touch them,
 * nor type before a marker at its line's start. As [from, to, from, to…] for `changeFilter`. */
export function protectedRanges(doc: Text): number[] {
  const ranges: number[] = [];
  for (let n = 1; n <= doc.lines; n++) {
    const line = doc.line(n);
    // From the line break before it, as an insertion at a range's very start isn't held back.
    if (line.text.startsWith(MARKER_PREFIX)) ranges.push(Math.max(line.from - 1, 0), Math.min(line.to + 1, doc.length));
  }
  return ranges;
}

/** What a marker's break toggle says and does: `words(continues, set)` its text and tooltip
 * (guessed or set), `toggle(page, continues)` sets the break before `page`. */
export interface BreakToggle {
  words: (continues: boolean, set: boolean) => { label: string; help: string };
  toggle: (page: number, continues: boolean) => void;
}

/** The breaks before the pages: `[i]` is the one before page `i + 2`. */
export const setBreaks = StateEffect.define<PageBreak[]>();

const breaksField = StateField.define<PageBreak[]>({
  create: () => [],
  update: (value, tr) => {
    for (const e of tr.effects) if (e.is(setBreaks)) return e.value;
    return value;
  },
});

class MarkerWidget extends WidgetType {
  readonly page: number;
  readonly label: string;
  readonly help: string;
  readonly brk: PageBreak | null;
  readonly toggle: BreakToggle | undefined;
  constructor(page: number, label: string, help: string, brk: PageBreak | null, toggle: BreakToggle | undefined) {
    super();
    this.page = page; this.label = label; this.help = help; this.brk = brk; this.toggle = toggle;
  }
  eq(other: MarkerWidget) {
    return other.page === this.page && other.label === this.label && other.help === this.help &&
      other.brk?.continues === this.brk?.continues && other.brk?.set === this.brk?.set;
  }
  toDOM() {
    const span = document.createElement("span");
    span.className = "cm-page-marker";
    const label = document.createElement("span");
    label.textContent = this.label;
    // What the markers are for, as the system shows a tooltip: when the pointer rests on one.
    if (this.help) label.title = this.help;
    span.append(label);
    const brk = this.brk, toggle = this.toggle, page = this.page;
    if (brk && toggle) {
      // The break before the page: the paragraph continues onto it, or it breaks there.
      const { label: words, help } = toggle.words(brk.continues, brk.set);
      const button = document.createElement("button");
      button.type = "button";
      button.className = "cm-page-break";
      button.classList.toggle("continues", brk.continues);
      button.classList.toggle("guessed", !brk.set);
      button.textContent = words;
      button.title = help;
      button.setAttribute("aria-pressed", String(brk.continues));
      button.addEventListener("mousedown", (e) => e.preventDefault());
      button.addEventListener("click", (e) => { e.preventDefault(); toggle.toggle(page, !brk.continues); });
      span.append(button);
    }
    return span;
  }
  ignoreEvent(e: Event) { return (e.target as HTMLElement | null)?.closest?.(".cm-page-break") != null; }
}

function decorations(view: EditorView, label: (page: number) => string, help: string, toggle: BreakToggle | undefined): DecorationSet {
  const builder = new RangeSetBuilder<Decoration>();
  const breaks = view.state.field(breaksField, false) ?? [];
  for (const { from, to } of view.visibleRanges) {
    for (let pos = from; pos <= to;) {
      const line = view.state.doc.lineAt(pos);
      const page = pageOfMarkerLine(line.text);
      if (page !== null) {
        const brk = breaks[page - 2] ?? null;
        builder.add(line.from, line.from, Decoration.line({ class: "cm-page-marker-line" }));
        builder.add(line.from, line.to, Decoration.replace({ widget: new MarkerWidget(page, label(page), help, brk, toggle) }));
      }
      pos = line.to + 1;
    }
  }
  return builder.finish();
}

/** Marker lines shown as `label(page)`, `help` their tooltip, kept whole, each with its break
 * toggle (`toggle`, the breaks given by `setBreaks`); `oncursor` hears the page the cursor is
 * in, at every move and change. */
export function pageMarkers(label: (page: number) => string, help: string, oncursor?: (page: number) => void, toggle?: BreakToggle): Extension {
  const plugin = ViewPlugin.fromClass(
    class {
      decorations: DecorationSet;
      constructor(view: EditorView) { this.decorations = decorations(view, label, help, toggle); }
      update(u: ViewUpdate) {
        const breaksChanged = u.transactions.some((tr) => tr.effects.some((e) => e.is(setBreaks)));
        if (u.docChanged || u.viewportChanged || breaksChanged) this.decorations = decorations(u.view, label, help, toggle);
      }
    },
    {
      decorations: (v) => v.decorations,
      provide: (p) => EditorView.atomicRanges.of((view) => view.plugin(p)?.decorations ?? Decoration.none),
    },
  );
  return [
    breaksField,
    plugin,
    EditorState.changeFilter.of((tr) => (tr.docChanged ? protectedRanges(tr.startState.doc) : true)),
    EditorView.updateListener.of((u) => {
      // At every move and change, the same page too: the listener decides what's taken.
      if (oncursor && (u.selectionSet || u.docChanged)) oncursor(pageAt(u.state.doc, u.state.selection.main.head));
    }),
  ];
}

/** The page (1-based) whose section `pos` is in: after the nearest marker before it. */
export function pageAt(doc: Text, pos: number): number {
  for (let n = doc.lineAt(pos).number; n >= 1; n--) {
    const page = pageOfMarkerLine(doc.line(n).text);
    if (page !== null) return page;
  }
  return 1;
}
