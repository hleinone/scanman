// The "[?]" marks Claude leaves for words it couldn't read, for Fill Gaps: finding them, the
// lines around one for editing, and where its mark is in them. As scanman-core's `gaps`,
// with columns in characters (as the application counts them) and selections in UTF-16
// (as text fields do).

export const MARKER = "[?]";

export interface Gap {
  /** 0-based line, and that line's text. */
  line: number;
  text: string;
  /** Characters before the mark on its line. */
  column: number;
  /** UTF-16 units before the mark on its line. */
  offset: number;
}

export interface Position { line: number; column: number }

export const chars = (s: string) => Array.from(s).length;

export function count(text: string): number {
  return text.split(MARKER).length - 1;
}

export function find(text: string): Gap[] {
  const gaps: Gap[] = [];
  text.split("\n").forEach((line, index) => {
    for (let at = line.indexOf(MARKER); at >= 0; at = line.indexOf(MARKER, at + MARKER.length)) {
      gaps.push({ line: index, text: line, column: chars(line.slice(0, at)), offset: at });
    }
  });
  return gaps;
}

export const compare = (a: Position, b: Position) => a.line - b.line || a.column - b.column;

/** The first gap after `position` (strictly). */
export function after(position: Position, text: string): Gap | undefined {
  return find(text).find((g) => compare(g, position) > 0);
}

/** The last gap before `position` (strictly). */
export function before(position: Position, text: string): Gap | undefined {
  return find(text).reverse().find((g) => compare(g, position) < 0);
}

/** Lines shown for editing around a line: the one before, the line, and the one after. */
export function contextRange(line: number, lineCount: number): [number, number] {
  const lo = Math.max(0, line - 1);
  return [lo, Math.max(lo, Math.min(lineCount, line + 2))];
}

/** Replaces lines `range` with the edited text; returns the lines and the range it covers. */
export function replace(range: [number, number], lines: string[], edited: string): { lines: string[]; range: [number, number] } {
  const replacement = edited.split("\n");
  const result = [...lines];
  result.splice(range[0], range[1] - range[0], ...replacement);
  return { lines: result, range: [range[0], range[0] + replacement.length] };
}

/** Where the gap's mark is in the context text starting at line `start` (UTF-16 offsets). */
export function selection(gap: Gap, lines: string[], start: number): [number, number] | null {
  if (gap.line < start || gap.line >= lines.length) return null;
  const head = lines.slice(start, gap.line).reduce((n, l) => n + l.length + 1, 0);
  return [head + gap.offset, head + gap.offset + MARKER.length];
}
