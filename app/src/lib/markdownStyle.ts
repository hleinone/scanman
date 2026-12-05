// Light Markdown styling in the editor, as the Swift version had it: headings bold (the same
// size, so nothing moves) with their hashes dimmed; image tag lines dimmed, red with a dotted
// underline when their area isn't marked, amber when the caption is still the default one
// (each with a tooltip saying what to do); code and link targets dimmed. Only the look
// changes, so find, spelling and markers work as on plain text. The line rules are
// crates/scanman-core/src/markdown.rs's.
import { RangeSetBuilder, StateEffect, StateField, type Extension } from "@codemirror/state";
import { Decoration, EditorView, ViewPlugin, type DecorationSet, type ViewUpdate } from "@codemirror/view";

/** Starts a page marker line (markers.ts). */
const MARKER_PREFIX = "\uE000";

export type StyleKind = "heading" | "mark" | "dim" | "missing" | "uncaptioned";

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
    for (const pattern of INLINE) {
      for (const m of line.matchAll(pattern)) {
        out.push({ from: from + m.index!, to: from + m.index! + m[0].length, kind: "dim" });
      }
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

const marks: Record<"heading" | "mark" | "dim", Decoration> = {
  heading: Decoration.mark({ class: "cm-md-heading" }),
  mark: Decoration.mark({ class: "cm-md-dim" }),
  dim: Decoration.mark({ class: "cm-md-dim" }),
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
      ".cm-md-heading": { fontWeight: "700" },
      ".cm-md-heading .cm-md-dim, .cm-md-dim": { color: "#8e8e93", fontWeight: "400" },
      ".cm-md-missing": { color: "#d70015", textDecoration: "underline dotted", textUnderlineOffset: "3px" },
      ".cm-md-uncaptioned": { color: "#b25000", textDecoration: "underline dotted", textUnderlineOffset: "3px" },
    }),
  ];
}
