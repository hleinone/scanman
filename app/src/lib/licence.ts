// A licence's SPDX expression ("(GPL-3.0 OR LGPL-3.0 OR MPL-2.0)") as words for people:
// "GPL-3.0, LGPL-3.0 or MPL-2.0". The identifiers stay as they are; AND and OR become the UI
// language's words, a run of the same one a list, and parentheses stay only around a mix
// inside another ("MIT or (Apache-2.0 and BSD-3-Clause)"). AND binds tighter than OR, as in
// SPDX. Anything that doesn't parse is shown as it is.

type Node = { id: string } | { op: "and" | "or"; parts: Node[] };

function parse(expression: string): Node | null {
  const tokens = expression.match(/\(|\)|[^\s()]+/g) ?? [];
  let at = 0;
  const peek = () => tokens[at]?.toUpperCase();
  const either = (op: "AND" | "OR", next: () => Node | null): Node | null => {
    const parts: Node[] = [];
    for (;;) {
      const part = next();
      if (!part) return null;
      // A run of the same operator is one list.
      if ("op" in part && part.op === op.toLowerCase()) parts.push(...part.parts);
      else parts.push(part);
      if (peek() !== op) break;
      at++;
    }
    return parts.length === 1 ? parts[0] : { op: op.toLowerCase() as "and" | "or", parts };
  };
  const atom = (): Node | null => {
    const token = tokens[at++];
    if (token === undefined || token === ")") return null;
    if (token === "(") {
      const inner = or();
      if (tokens[at++] !== ")") return null;
      return inner;
    }
    let id = token;
    // "GPL-2.0 WITH Classpath-exception-2.0" stays one licence.
    while (peek() === "WITH" && tokens[at + 1] && tokens[at + 1] !== "(" && tokens[at + 1] !== ")") {
      id += ` WITH ${tokens[at + 1]}`;
      at += 2;
    }
    return { id };
  };
  const and = () => either("AND", atom);
  const or = () => either("OR", and);
  const node = or();
  return node && at === tokens.length ? node : null;
}

function words(node: Node, word: { and: string; or: string }, inner: boolean): string {
  if ("id" in node) return node.id;
  const parts = node.parts.map((p) => words(p, word, true));
  const text = `${parts.slice(0, -1).join(", ")} ${word[node.op]} ${parts[parts.length - 1]}`;
  return inner ? `(${text})` : text;
}

/** `expression` in words, with `word.and` and `word.or` ("and", "or"; "ja", "tai"). */
export function licenceWords(expression: string, word: { and: string; or: string }): string {
  const node = parse(expression.trim());
  return node ? words(node, word, false) : expression;
}
