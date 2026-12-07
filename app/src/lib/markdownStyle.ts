// Light Markdown styling in the editor, as the Swift version had it: headings bold and teal
// (the same size, so nothing moves) with their hashes dimmed; emphasis shown (italic, bold,
// underlined, struck through) with its marks dimmed, never hidden; image tag lines dimmed, red with a dotted
// underline when their area isn't marked, amber when the caption is still the default one
// (each with a tooltip saying what to do); code and link targets dimmed. Only the look
// changes, so find, spelling and markers work as on plain text. The line rules are
// crates/scanman-core/src/markdown.rs's.
import { RangeSetBuilder, StateEffect, StateField, type Extension } from "@codemirror/state";
import { Decoration, EditorView, ViewPlugin, type DecorationSet, type ViewUpdate } from "@codemirror/view";

/** Starts a page marker line (markers.ts). */
const MARKER_PREFIX = "\uE000";

export type StyleKind = "heading" | "mark" | "dim" | "missing" | "uncaptioned" | "em" | "strong" | "underline" | "strike";

/** A styled range of the text (UTF-16 offsets, as CodeMirror's). `line` styles are whole lines. */
export interface Styled { from: number; to: number; kind: StyleKind; line?: boolean }

const SPACES = /^[ \t]+|[ \t]+$/g;

/** "# Title" → 1 … "###### Title" → 6; else null. */
export function headingLevel(line: string): number | null {
  const t = line.replace(SPACES, "");
  const hashes = /^#*/.exec(t)![0].length;
  if (hashes < 1 || hashes > 6) return null;
  const rest = t.slice(hashes);
  return rest === "" || rest.startsWith(" ") ? hashes : null;
}

/** An image on its own line: `![description](target)` → its target; else null. */
export function imageTarget(line: string): string | null {
  const m = /^!\[[^\]]*\]\(([^()\s]+)\)$/.exec(line.replace(SPACES, ""));
  return m ? m[1] : null;
}

/** An image tag line's caption (`![caption](…)`). */
export function captionInLine(line: string): string {
  return /^!\[([^\]]*)\]/.exec(line.replace(SPACES, ""))?.[1] ?? "";
}

/** The area id of an image tag line (`![…](figure:ID)`), if it is one. */
export function figureIdInLine(line: string): string | null {
  const target = imageTarget(line);
  return target?.startsWith("figure:") && target.length > 7 ? target.slice(7) : null;
}

function isListItem(line: string): boolean {
  return /^[ \t]*(?:[-–•*+]|\d{1,3}[.)])\s/.test(line);
}

const INLINE = [/`[^`\n]+`/g, /\]\([^)\s]*\)/g, /<[a-zA-Z][a-zA-Z0-9+.-]*:[^>\s]*>/g, /\b(?:https?:\/\/|www\.)[^\s<>()]+/g];

const PUNCTUATION = /[\p{P}\p{S}]/u;
const SPACE = /\s/u;

/** A run of `*`, `_` or `~` in `text` from `at` that can open emphasis or close it, by
 * CommonMark's flanking rules: opening when followed by text (not a space, and after a space
 * or punctuation when followed by punctuation), closing the other way round. `_` doesn't
 * open or close inside a word. */
function flanking(text: string, at: number, length: number): { open: boolean; close: boolean } {
  const before = at > 0 ? text[at - 1] : " ";
  const after = at + length < text.length ? text[at + length] : " ";
  const left = !SPACE.test(after) && (!PUNCTUATION.test(after) || SPACE.test(before) || PUNCTUATION.test(before));
  const right = !SPACE.test(before) && (!PUNCTUATION.test(before) || SPACE.test(after) || PUNCTUATION.test(after));
  if (text[at] === "_") {
    return { open: left && (!right || PUNCTUATION.test(before)), close: right && (!left || PUNCTUATION.test(after)) };
  }
  return { open: left, close: right };
}

/** Emphasis in one line (`*x*`, `_x_`, `**x**`, `__x__`, `***x***`, `~~x~~`, `<u>x</u>`), as
 * ranges of the line: each span's inside and its marks. `skip`: ranges not to look in (code,
 * link targets). Simpler than CommonMark's delimiter algorithm but by its rules for what can
 * open and close, so `2 * 3`, `snake_case` and a lone `*` stay plain. */
export function emphasis(line: string, skip: [number, number][] = []): { from: number; to: number; kind: StyleKind }[] {
  const out: { from: number; to: number; kind: StyleKind }[] = [];
  const skipped = (i: number) => skip.some(([a, b]) => i >= a && i < b);
  // Delimiter runs, left to right.
  const runs: { at: number; length: number; ch: string; open: boolean; close: boolean }[] = [];
  for (let i = 0; i < line.length; ) {
    const ch = line[i];
    if ((ch === "*" || ch === "_" || ch === "~") && !skipped(i) && (i === 0 || line[i - 1] !== "\\")) {
      let j = i;
      while (j < line.length && line[j] === ch) j++;
      runs.push({ at: i, length: j - i, ch, ...flanking(line, i, j - i) });
      i = j;
    } else i++;
  }
  // Each closer matches the nearest opener of the same kind before it.
  const open: typeof runs = [];
  for (const run of runs) {
    if (run.close) {
      let k = open.length - 1;
      while (k >= 0 && !(open[k].ch === run.ch && (run.ch !== "~" || (open[k].length === 2 && run.length === 2))
        && !((open[k].open && open[k].close || run.open && run.close) && (open[k].length + run.length) % 3 === 0
          && (open[k].length % 3 !== 0 || run.length % 3 !== 0)))) k--;
      if (k >= 0) {
        const opener = open[k];
        open.length = k;
        if (run.ch === "~") {
          out.push({ from: opener.at, to: opener.at + 2, kind: "mark" }, { from: opener.at + 2, to: run.at, kind: "strike" },
            { from: run.at, to: run.at + 2, kind: "mark" });
          continue;
        }
        // Inner to outer: one or two marks at a time, as CommonMark does.
        let a = opener.length, b = run.length;
        let inner = opener.at + a, end = run.at;
        while (a > 0 && b > 0) {
          const n = a >= 2 && b >= 2 ? 2 : 1;
          out.push({ from: inner - n, to: inner, kind: "mark" }, { from: inner, to: end, kind: n === 2 ? "strong" : "em" },
            { from: end, to: end + n, kind: "mark" });
          inner -= n; end += n; a -= n; b -= n;
        }
        if (a > 0) open.push({ ...opener, length: a });
        if (b > 0 && run.open) open.push({ ...run, at: run.at + run.length - b, length: b });
        continue;
      }
    }
    if (run.open) open.push(run);
  }
  for (const m of line.matchAll(/<u>(.+?)<\/u>/g)) {
    if (skipped(m.index!)) continue;
    const at = m.index!;
    out.push({ from: at, to: at + 3, kind: "mark" }, { from: at + 3, to: at + 3 + m[1].length, kind: "underline" },
      { from: at + 3 + m[1].length, to: at + m[0].length, kind: "mark" });
  }
  return out;
}

/** How the text is styled. `figures`: the ids of image areas there are (a tag of another is
 * missing its area); without it, every tag is dimmed alike. `defaultCaption`: the caption a
 * new area's tag gets, which a tag with an area should have replaced. */
export function styles(text: string, figures?: ReadonlySet<string>, defaultCaption?: string): Styled[] {
  const out: Styled[] = [];
  let fence: string | null = null;
  let previousBlank = true;
  let offset = 0;
  for (const line of text.split("\n")) {
    const from = offset, to = offset + line.length;
    offset = to + 1;
    const trimmed = line.trim();
    const isFence = trimmed.startsWith("```") || trimmed.startsWith("~~~");
    if (fence !== null) {
      out.push({ from, to, kind: "dim", line: true });
      if (isFence && trimmed[0] === fence) fence = null;
      previousBlank = false;
      continue;
    }
    if (isFence) {
      fence = trimmed[0];
      out.push({ from, to, kind: "dim", line: true });
      previousBlank = false;
      continue;
    }
    if (/^( {4}|\t)/.test(line) && trimmed && previousBlank && !isListItem(trimmed)) {
      // An indented code block, going on while its lines are indented.
      out.push({ from, to, kind: "dim", line: true });
      continue;
    }
    previousBlank = trimmed === "";
    if (line.startsWith(MARKER_PREFIX)) continue;
    const level = headingLevel(line);
    if (level !== null) {
      out.push({ from, to, kind: "heading", line: true });
      const at = line.indexOf("#");
      out.push({ from: from + at, to: from + at + level, kind: "mark" });
    } else if (imageTarget(line) !== null) {
      const id = figureIdInLine(line);
      const kind = figures && id !== null && !figures.has(id) ? "missing"
        : defaultCaption && captionInLine(line).trim().toLowerCase() === defaultCaption.trim().toLowerCase() ? "uncaptioned"
        : "dim";
      out.push({ from, to, kind, line: true });
      continue;
    }
    const skip: [number, number][] = [];
    for (const pattern of INLINE) {
      for (const m of line.matchAll(pattern)) {
        out.push({ from: from + m.index!, to: from + m.index! + m[0].length, kind: "dim" });
        skip.push([m.index!, m.index! + m[0].length]);
      }
    }
    const start = level !== null ? line.indexOf("#") + level : 0;
    for (const e of emphasis(line.slice(start), skip.map(([a, b]) => [a - start, b - start]))) {
      out.push({ from: from + start + e.from, to: from + start + e.to, kind: e.kind });
    }
  }
  return out;
}

/** The help on an image tag that needs something done. */
export interface TagHelp {
  /** On a tag whose area isn't there. */
  missing: string;
  /** On a tag still with the default caption. */
  uncaptioned: string;
  /** The caption a new area's tag gets. */
  defaultCaption: string;
}

/** The image areas there are now (they change as areas are drawn and removed). */
export const setFigures = StateEffect.define<ReadonlySet<string> | undefined>();

const figuresField = StateField.define<ReadonlySet<string> | undefined>({
  create: () => undefined,
  update(value, tr) {
    for (const e of tr.effects) if (e.is(setFigures)) value = e.value;
    return value;
  },
});

const marks: Record<Exclude<StyleKind, "missing" | "uncaptioned">, Decoration> = {
  heading: Decoration.mark({ class: "cm-md-heading" }),
  mark: Decoration.mark({ class: "cm-md-dim" }),
  dim: Decoration.mark({ class: "cm-md-dim" }),
  em: Decoration.mark({ class: "cm-md-em" }),
  strong: Decoration.mark({ class: "cm-md-strong" }),
  underline: Decoration.mark({ class: "cm-md-underline" }),
  strike: Decoration.mark({ class: "cm-md-strike" }),
};

function build(view: EditorView, help: TagHelp): DecorationSet {
  const ranges = styles(view.state.doc.toString(), view.state.field(figuresField), help.defaultCaption)
    .filter((s) => s.to > s.from)
    .sort((a, b) => a.from - b.from || (b.line ? 1 : 0) - (a.line ? 1 : 0));
  const builder = new RangeSetBuilder<Decoration>();
  for (const s of ranges) {
    const mark = s.kind === "missing" || s.kind === "uncaptioned"
      ? Decoration.mark({ class: `cm-md-${s.kind}`, attributes: { title: help[s.kind] } })
      : marks[s.kind];
    builder.add(s.from, s.to, mark);
  }
  return builder.finish();
}

/** The styling, done again as the text or the image areas change. `figures`: the areas at
 * first (`setFigures` changes them). */
export function markdownStyle(figures: ReadonlySet<string> | undefined, help: TagHelp): Extension {
  return [
    figuresField.init(() => figures),
    ViewPlugin.fromClass(
      class {
        decorations: DecorationSet;
        constructor(view: EditorView) { this.decorations = build(view, help); }
        update(u: ViewUpdate) {
          if (u.docChanged || u.startState.field(figuresField) !== u.state.field(figuresField)) this.decorations = build(u.view, help);
        }
      },
      { decorations: (v) => v.decorations },
    ),
    EditorView.baseTheme({
      ".cm-md-heading": { fontWeight: "700", color: "var(--heading)" },
      ".cm-md-em": { fontStyle: "italic" },
      ".cm-md-strong": { fontWeight: "700" },
      ".cm-md-underline": { textDecoration: "underline", textUnderlineOffset: "2px" },
      ".cm-md-strike": { textDecoration: "line-through" },
      ".cm-md-heading .cm-md-dim, .cm-md-dim": { color: "var(--dim)", fontWeight: "400" },
      ".cm-md-missing": { color: "var(--missing)", textDecoration: "underline dotted", textUnderlineOffset: "3px" },
      ".cm-md-uncaptioned": { color: "var(--warning-text)", textDecoration: "underline dotted", textUnderlineOffset: "3px" },
    }),
  ];
}
