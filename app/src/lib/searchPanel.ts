// Find & Replace (⌘F) in the application's own look: CodeMirror's search, with a panel of
// the application's sizes. Find on the first line, Replace on the second (not in read-only
// text), the options together on the third.
import {
  SearchQuery, closeSearchPanel, findNext, findPrevious, getSearchQuery, replaceAll, replaceNext, selectMatches,
  setSearchQuery,
} from "@codemirror/search";
import { EditorView, type Panel, type ViewUpdate } from "@codemirror/view";

/** The panel for `view`, worded by the editor's phrases (the UI's language). */
export function searchPanel(view: EditorView): Panel {
  const phrase = (p: string) => view.state.phrase(p);
  const make = <K extends keyof HTMLElementTagNameMap>(tag: K, props: Record<string, string> = {}, ...children: (Node | string)[]) => {
    const el = document.createElement(tag);
    for (const [k, v] of Object.entries(props)) el.setAttribute(k, v);
    el.append(...children);
    return el;
  };
  const query = getSearchQuery(view.state);
  const field = make("input", { type: "text", "main-field": "true", placeholder: phrase("Find"), "aria-label": phrase("Find") });
  const replacement = make("input", { type: "text", placeholder: phrase("Replace"), "aria-label": phrase("Replace") });
  const box = (label: string) => {
    const input = make("input", { type: "checkbox" });
    return { input, label: make("label", {}, input, label) };
  };
  const caseBox = box(phrase("match case")), regexpBox = box(phrase("regexp")), wordBox = box(phrase("by word"));
  const button = (label: string, action: () => void, props: Record<string, string> = {}) => {
    const b = make("button", { type: "button", ...props }, label);
    b.addEventListener("click", action);
    return b;
  };

  function show(q: SearchQuery) {
    field.value = q.search;
    replacement.value = q.replace;
    caseBox.input.checked = q.caseSensitive;
    regexpBox.input.checked = q.regexp;
    wordBox.input.checked = q.wholeWord;
  }
  show(query);

  function commit() {
    const q = new SearchQuery({
      search: field.value, replace: replacement.value, caseSensitive: caseBox.input.checked,
      regexp: regexpBox.input.checked, wholeWord: wordBox.input.checked,
    });
    if (!q.eq(getSearchQuery(view.state))) view.dispatch({ effects: setSearchQuery.of(q) });
  }
  for (const input of [field, replacement]) input.addEventListener("input", commit);
  for (const b of [caseBox, regexpBox, wordBox]) b.input.addEventListener("change", commit);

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
      field,
      make("span", { class: "sc-group" },
        button("‹", () => findPrevious(view), { title: phrase("previous"), "aria-label": phrase("previous") }),
        button("›", () => findNext(view), { title: phrase("next"), "aria-label": phrase("next") })),
      button(phrase("all"), () => selectMatches(view)),
      make("span", { class: "sc-spacer" }),
      button("×", close, { class: "sc-close", title: phrase("close"), "aria-label": phrase("close") })),
    ...(readOnly ? [] : [make("div", { class: "sc-row" },
      replacement,
      button(phrase("replace"), () => replaceNext(view)),
      button(phrase("replace all"), () => replaceAll(view)))]),
    make("div", { class: "sc-row sc-options" }, caseBox.label, regexpBox.label, wordBox.label),
  );
  dom.addEventListener("keydown", (e) => {
    if (e.key === "Escape") { e.preventDefault(); close(); }
  });

  return {
    dom,
    top: true,
    update(u: ViewUpdate) {
      // Changed from outside (⌘E, Find Next with a new selection…): the fields follow.
      for (const tr of u.transactions) {
        for (const e of tr.effects) if (e.is(setSearchQuery) && !e.value.eq(new SearchQuery({
          search: field.value, replace: replacement.value, caseSensitive: caseBox.input.checked,
          regexp: regexpBox.input.checked, wholeWord: wordBox.input.checked,
        }))) show(e.value);
      }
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
  ".sc-row input[type=text]": {
    font: "inherit", width: "240px", minWidth: "160px", flexShrink: "1", height: "26px", boxSizing: "border-box",
    padding: "3px 7px", border: "1px solid #d9d9de", borderRadius: "6px", background: "white", color: "#1d1d1f",
  },
  ".sc-row input[type=text]:focus": { outline: "2px solid #1f6fd6", outlineOffset: "0" },
  ".sc-row button": { height: "26px", boxSizing: "border-box", padding: "0 10px" },
  ".sc-group": { display: "inline-flex" },
  ".sc-group button": { padding: "0 9px", fontSize: "15px", lineHeight: "1" },
  ".sc-group button:first-child": { borderRadius: "6px 0 0 6px" },
  ".sc-group button:last-child": { borderRadius: "0 6px 6px 0", marginLeft: "-1px" },
  ".sc-spacer": { flex: "1" },
  ".sc-close": {
    width: "24px", height: "24px", padding: "0", border: "none", background: "transparent", fontSize: "16px",
    lineHeight: "24px", color: "#6e6e73", borderRadius: "5px",
  },
  ".sc-close:hover": { background: "rgba(0, 0, 0, 0.06)", color: "#1d1d1f" },
  ".sc-options": { gap: "14px", color: "#1d1d1f", whiteSpace: "nowrap" },
  ".sc-options label": { display: "inline-flex", alignItems: "center", gap: "5px" },
  ".sc-options input": { margin: "0" },
});
