// Page marker lines in the document text: a private-use character and the page's number
// (crates/scanman-core/src/document_text.rs), shown as a grey "— Page 4 —" that can't be
// typed into or deleted, and where the cursor is, in which page's section.
import { EditorState, RangeSetBuilder, type Extension, type Text } from "@codemirror/state";
import { Decoration, EditorView, ViewPlugin, WidgetType, type DecorationSet, type ViewUpdate } from "@codemirror/view";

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

class MarkerWidget extends WidgetType {
  readonly label: string;
  readonly help: string;
  constructor(label: string, help: string) { super(); this.label = label; this.help = help; }
  eq(other: MarkerWidget) { return other.label === this.label && other.help === this.help; }
  toDOM() {
    const span = document.createElement("span");
    span.className = "cm-page-marker";
    span.textContent = this.label;
    // What the markers are for, as the system shows a tooltip: when the pointer rests on one.
    if (this.help) span.title = this.help;
    return span;
  }
  ignoreEvent() { return false; }
}

function decorations(view: EditorView, label: (page: number) => string, help: string): DecorationSet {
  const builder = new RangeSetBuilder<Decoration>();
  for (const { from, to } of view.visibleRanges) {
    for (let pos = from; pos <= to;) {
      const line = view.state.doc.lineAt(pos);
      const page = pageOfMarkerLine(line.text);
      if (page !== null) {
        builder.add(line.from, line.from, Decoration.line({ class: "cm-page-marker-line" }));
        builder.add(line.from, line.to, Decoration.replace({ widget: new MarkerWidget(label(page), help) }));
      }
      pos = line.to + 1;
    }
  }
  return builder.finish();
}

/** Marker lines shown as `label(page)`, `help` their tooltip, kept whole; `oncursor` hears the
 * page the cursor is in. */
export function pageMarkers(label: (page: number) => string, help: string, oncursor?: (page: number) => void): Extension {
  const plugin = ViewPlugin.fromClass(
    class {
      decorations: DecorationSet;
      constructor(view: EditorView) { this.decorations = decorations(view, label, help); }
      update(u: ViewUpdate) {
        if (u.docChanged || u.viewportChanged) this.decorations = decorations(u.view, label, help);
      }
    },
    {
      decorations: (v) => v.decorations,
      provide: (p) => EditorView.atomicRanges.of((view) => view.plugin(p)?.decorations ?? Decoration.none),
    },
  );
  let last = 0;
  return [
    plugin,
    EditorState.changeFilter.of((tr) => (tr.docChanged ? protectedRanges(tr.startState.doc) : true)),
    EditorView.updateListener.of((u) => {
      if (!oncursor || !(u.selectionSet || u.docChanged)) return;
      const doc = u.state.doc;
      const head = doc.lineAt(u.state.selection.main.head).number;
      let page = 1;
      for (let n = head; n >= 1; n--) {
        const p = pageOfMarkerLine(doc.line(n).text);
        if (p !== null) { page = p; break; }
      }
      if (page !== last) { last = page; oncursor(page); }
    }),
  ];
}
