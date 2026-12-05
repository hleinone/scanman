// Find & Replace (⌘F) in the application's own look: CodeMirror's search, with a panel of
// the application's sizes. The Find field with its options inside its right end (Aa, ab, .*),
// how many it found ("3/20") and ‹ ›, then Replace on a second line (not in read-only text).
import {
  SearchQuery, closeSearchPanel, findNext, findPrevious, getSearchQuery, replaceAll, replaceNext, setSearchQuery,
} from "@codemirror/search";
import { EditorView, type Panel, type ViewUpdate } from "@codemirror/view";

/** Counting stops here ("1000+"). */
const MOST = 1000;

/** The matches of `query` in `view`, and which of them is selected (0: none), counted up to
 * MOST. Null if the query is empty or not a valid regular expression. */
export function matchCount(view: EditorView, query: SearchQuery): { current: number; total: number } | null {
  if (!query.search || !query.valid) return null;
  const { from, to } = view.state.selection.main;
  const cursor = query.getCursor(view.state);
  let total = 0, current = 0;
  for (let next = cursor.next(); !next.done; next = cursor.next()) {
    total++;
    if (next.value.from === from && next.value.to === to) current = total;
    if (total >= MOST) break;
  }
  return { current, total };
}

/** Close's ×: two strokes centred in a 10 px box. */
function crossIcon(): SVGSVGElement {
  const ns = "http://www.w3.org/2000/svg";
  const svg = document.createElementNS(ns, "svg");
  for (const [k, v] of Object.entries({ width: "10", height: "10", viewBox: "0 0 10 10", "aria-hidden": "true" })) svg.setAttribute(k, v);
  const path = document.createElementNS(ns, "path");
  for (const [k, v] of Object.entries({ d: "M1 1l8 8M9 1l-8 8", stroke: "currentColor", "stroke-width": "1.6", "stroke-linecap": "round" })) path.setAttribute(k, v);
  svg.append(path);
  return svg;
}

/** The panel for `view`, worded by the editor's phrases (the UI's language). */
export function searchPanel(view: EditorView): Panel {
  const phrase = (p: string) => view.state.phrase(p);
  const make = <K extends keyof HTMLElementTagNameMap>(tag: K, props: Record<string, string> = {}, ...children: (Node | string)[]) => {
    const el = document.createElement(tag);
    for (const [k, v] of Object.entries(props)) el.setAttribute(k, v);
    el.append(...children);
    return el;
  };
  const field = make("input", { type: "text", "main-field": "true", placeholder: phrase("Find"), "aria-label": phrase("Find") });
  const replacement = make("input", { type: "text", placeholder: phrase("Replace"), "aria-label": phrase("Replace") });
  const button = (label: string | Node, action: () => void, props: Record<string, string> = {}) => {
    const b = make("button", { type: "button", ...props }, label);
    b.addEventListener("click", action);
    return b;
  };

  // The options: toggles inside the Find field, ⌥⌘C, ⌥⌘W and ⌥⌘R as in VS Code.
  const options = { caseSensitive: false, wholeWord: false, regexp: false };
  type Option = keyof typeof options;
  const toggle = (option: Option, label: Node | string, name: string, key: string) => {
    const b = button(label, () => { options[option] = !options[option]; commit(); field.focus(); },
      { class: "sc-toggle", title: `${name} (⌥⌘${key})`, "aria-label": name, "aria-pressed": "false" });
    return { option, b, code: `Key${key}` };
  };
  const toggles = [
    toggle("caseSensitive", "Aa", phrase("match case"), "C"),
    toggle("wholeWord", make("u", {}, make("b", {}, "ab")), phrase("by word"), "W"),
    toggle("regexp", ".*", phrase("regexp"), "R"),
  ];
  const counter = make("span", { class: "sc-count", "aria-live": "polite" });

  const typed = () => new SearchQuery({ search: field.value, replace: replacement.value, ...options });

  function show(q: SearchQuery) {
    field.value = q.search;
    replacement.value = q.replace;
    options.caseSensitive = q.caseSensitive;
    options.wholeWord = q.wholeWord;
    options.regexp = q.regexp;
    for (const t of toggles) t.b.setAttribute("aria-pressed", String(options[t.option]));
  }

  function count() {
    const q = getSearchQuery(view.state);
    const bad = !!q.search && !q.valid;
    field.classList.toggle("sc-invalid", bad);
    field.title = bad ? phrase("invalid regexp") : "";
    const n = matchCount(view, q);
    const most = (k: number) => (k >= MOST ? `${MOST}+` : String(k));
    counter.textContent = !n ? "" : n.total === 0 ? phrase("No results") : `${n.current || "?"}/${most(n.total)}`;
    counter.classList.toggle("sc-none", !!n && n.total === 0);
  }

  function commit() {
    const q = typed();
    for (const t of toggles) t.b.setAttribute("aria-pressed", String(options[t.option]));
    if (!q.eq(getSearchQuery(view.state))) view.dispatch({ effects: setSearchQuery.of(q) });
    count();
  }
  show(getSearchQuery(view.state));
  count();
  for (const input of [field, replacement]) input.addEventListener("input", commit);

  const close = () => { closeSearchPanel(view); view.focus(); };
  field.addEventListener("keydown", (e) => {
    if (e.key === "Enter") { e.preventDefault(); (e.shiftKey ? findPrevious : findNext)(view); }
  });
  replacement.addEventListener("keydown", (e) => {
    if (e.key === "Enter") { e.preventDefault(); replaceNext(view); }
  });

  const readOnly = view.state.readOnly;
  const dom = make("div", { class: "sc-search", role: "search" },
    make("div", { class: "sc-row" },
      make("span", { class: "sc-field" }, field, make("span", { class: "sc-toggles" }, ...toggles.map((t) => t.b))),
      make("span", { class: "sc-group" },
        button("‹", () => findPrevious(view), { title: phrase("previous"), "aria-label": phrase("previous") }),
        button("›", () => findNext(view), { title: phrase("next"), "aria-label": phrase("next") })),
      counter,
      make("span", { class: "sc-spacer" }),
      button(crossIcon(), close, { class: "sc-close", title: phrase("close"), "aria-label": phrase("close") })),
    ...(readOnly ? [] : [make("div", { class: "sc-row" },
      make("span", { class: "sc-field" }, replacement),
      button(phrase("replace"), () => replaceNext(view)),
      button(phrase("replace all"), () => replaceAll(view)))]),
  );
  dom.addEventListener("keydown", (e) => {
    if (e.key === "Escape") { e.preventDefault(); close(); return; }
    const t = e.metaKey && e.altKey && !e.shiftKey && !e.ctrlKey ? toggles.find((x) => x.code === e.code) : undefined;
    if (t) { e.preventDefault(); options[t.option] = !options[t.option]; commit(); }
  });

  return {
    dom,
    top: true,
    update(u: ViewUpdate) {
      // Changed from outside (⌘E, Find Next with a new selection…): the fields follow.
      for (const tr of u.transactions) {
        for (const e of tr.effects) if (e.is(setSearchQuery) && !e.value.eq(typed())) show(e.value);
      }
      if (u.docChanged || u.selectionSet || u.transactions.some((tr) => tr.effects.some((e) => e.is(setSearchQuery)))) count();
    },
  };
}

/** The panel's look: the application's control sizes and fixed colours. */
export const searchPanelTheme = EditorView.theme({
  ".cm-panels-top": { borderBottom: "1px solid #d8d8dc", background: "#f6f6f8" },
  ".sc-search": {
    padding: "8px 10px", display: "flex", flexDirection: "column", gap: "6px",
    fontFamily: "-apple-system, BlinkMacSystemFont, 'Segoe UI', system-ui, sans-serif", fontSize: "13px",
  },
  ".sc-row": { display: "flex", alignItems: "center", gap: "6px", flexWrap: "nowrap" },
  ".sc-field": { position: "relative", display: "inline-flex", alignItems: "center", flexShrink: "1" },
  ".sc-row input[type=text]": {
    font: "inherit", width: "280px", minWidth: "180px", flexShrink: "1", height: "26px", boxSizing: "border-box",
    padding: "3px 7px", border: "1px solid #d9d9de", borderRadius: "6px", background: "white", color: "#1d1d1f",
  },
  ".sc-row input[main-field]": { paddingRight: "76px" },
  ".sc-row input[type=text]:focus": { outline: "2px solid #1f6fd6", outlineOffset: "0" },
  ".sc-row input.sc-invalid": { borderColor: "#d1342c", background: "#fdf0ef" },
  ".sc-row input.sc-invalid:focus": { outline: "2px solid #d1342c" },
  ".sc-toggles": { position: "absolute", right: "3px", top: "3px", display: "flex", gap: "1px" },
  ".sc-row .sc-toggle": {
    height: "20px", minWidth: "23px", padding: "0 3px", border: "1px solid transparent", borderRadius: "4px",
    background: "transparent", color: "#6e6e73", fontSize: "12px", lineHeight: "18px",
    fontFamily: "ui-monospace, SFMono-Regular, Menlo, monospace",
  },
  ".sc-row .sc-toggle:hover": { background: "rgba(0, 0, 0, 0.06)", color: "#1d1d1f" },
  ".sc-row .sc-toggle[aria-pressed=true]": { background: "#1f6fd6", borderColor: "#1f6fd6", color: "white" },
  ".sc-count": { minWidth: "52px", color: "#6e6e73", fontVariantNumeric: "tabular-nums", whiteSpace: "nowrap" },
  ".sc-count.sc-none": { color: "#d1342c" },
  ".sc-row button": { height: "26px", boxSizing: "border-box", padding: "0 10px" },
  ".sc-group": { display: "inline-flex" },
  ".sc-group button": { padding: "0 9px", fontSize: "15px", lineHeight: "1" },
  ".sc-group button:first-child": { borderRadius: "6px 0 0 6px" },
  ".sc-group button:last-child": { borderRadius: "0 6px 6px 0", marginLeft: "-1px" },
  ".sc-spacer": { flex: "1" },
  ".sc-row .sc-close": {
    width: "24px", height: "24px", padding: "0", border: "none", background: "transparent", color: "#6e6e73",
    borderRadius: "50%", display: "inline-flex", alignItems: "center", justifyContent: "center", flexShrink: "0",
  },
  ".sc-close svg": { display: "block" },
  ".sc-row .sc-close:hover": { background: "rgba(0, 0, 0, 0.06)", color: "#1d1d1f" },
});
