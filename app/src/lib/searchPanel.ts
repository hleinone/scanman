// Find & Replace (⌘F) in the application's own look: CodeMirror's search, with a panel of
// the application's sizes. The Find field with its options inside its right end (Aa, ab, .*),
// how many it found ("3/20") and ‹ ›, then Replace on a second line (turned off in read-only text,
// saying why).
// It packs itself like the bars (packed.ts): the fields shrink, then (tight) Replace and Replace
// All show icons, then (compact) the count moves inside the Find field.
import {
  SearchQuery, closeSearchPanel, findNext, findPrevious, getSearchQuery, replaceAll, replaceNext, setSearchQuery,
} from "@codemirror/search";
import { EditorView, type Panel, type ViewUpdate } from "@codemirror/view";
import { iconElement, type IconName } from "./icons";
import { packed } from "./packed";
import { searched } from "./brokenWords";
import { modHeld, shortcut } from "./shortcuts";

/** The query typed for each one sent (`searched`), to show it back as typed. */
const typedOf = new WeakMap<SearchQuery, SearchQuery>();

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
  const button = (label: string | Node, action: () => void, props: Record<string, string> = {}, ...more: Node[]) => {
    const b = make("button", { type: "button", ...props }, label, ...more);
    b.addEventListener("click", action);
    return b;
  };

  // The options: toggles inside the Find field, ⌥⌘C, ⌥⌘W and ⌥⌘R as in VS Code (Ctrl+Alt elsewhere).
  const options = { caseSensitive: false, wholeWord: false, regexp: false };
  type Option = keyof typeof options;
  const toggle = (option: Option, label: Node | string, name: string, key: string) => {
    const b = button(label, () => { options[option] = !options[option]; commit(); field.focus(); },
      { class: "sc-toggle", title: `${name} (${shortcut(`Mod+Alt+${key}`)})`, "aria-label": name, "aria-pressed": "false" });
    return { option, b, code: `Key${key}` };
  };
  const toggles = [
    toggle("caseSensitive", "Aa", phrase("match case"), "C"),
    toggle("wholeWord", make("u", {}, make("b", {}, "ab")), phrase("by word"), "W"),
    toggle("regexp", ".*", phrase("regexp"), "R"),
  ];
  const counter = make("span", { class: "sc-count", "aria-live": "polite" });
  // The same count inside the field when compact; "No results" shortened to 0.
  const inner = make("span", { class: "sc-count sc-inner", "aria-hidden": "true" });

  const typed = () => new SearchQuery({ search: field.value, replace: replacement.value, ...options });
  /** The query last sent for `typed()`: not shown back in the fields. */
  let sent: SearchQuery | null = null;

  function show(shown: SearchQuery) {
    const q = typedOf.get(shown) ?? shown;
    field.value = q.search;
    replacement.value = q.replace;
    options.caseSensitive = q.caseSensitive;
    options.wholeWord = q.wholeWord;
    options.regexp = q.regexp;
    for (const t of toggles) t.b.setAttribute("aria-pressed", String(options[t.option]));
  }

  function count() {
    const q = getSearchQuery(view.state);
    const bad = !!q.search && !q.valid && !(sent && q.eq(sent));
    field.classList.toggle("sc-invalid", bad);
    field.title = bad ? phrase("invalid regexp") : "";
    const n = matchCount(view, q);
    const most = (k: number) => (k >= MOST ? `${MOST}+` : String(k));
    counter.textContent = !n ? "" : n.total === 0 ? phrase("No results") : `${n.current || "?"}/${most(n.total)}`;
    counter.classList.toggle("sc-none", !!n && n.total === 0);
    inner.textContent = n && n.total === 0 ? "0" : counter.textContent;
    inner.title = n && n.total === 0 ? phrase("No results") : "";
    inner.classList.toggle("sc-none", !!n && n.total === 0);
  }

  function commit() {
    const q = searched(typed());
    typedOf.set(q, typed());
    sent = q;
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

  // The typed text stops before the options (and the count, when it's in the field).
  const optionsBox = make("span", { class: "sc-toggles" }, inner, ...toggles.map((t) => t.b));
  const room = new ResizeObserver(() => { field.style.paddingRight = `${optionsBox.offsetWidth + 6}px`; });
  room.observe(optionsBox);
  const readOnly = view.state.readOnly;
  // A name, or its icon when tight (the name stays in the tooltip).
  const labelled = (icon: IconName, name: string, action: () => void) =>
    button(make("span", { class: "sc-label" }, name), action, { class: "sc-named", title: name, "aria-label": name },
      make("span", { class: "sc-icon", "aria-hidden": "true" }, iconElement(icon)));
  // In read-only text Replace is there but off, its tooltip saying why and where to replace.
  const replaceRow = make("div", { class: "sc-row" },
    make("span", { class: "sc-field" }, replacement),
    labelled("replace", phrase("replace"), () => replaceNext(view)),
    labelled("replaceAll", phrase("replace all"), () => replaceAll(view)));
  if (readOnly) {
    const why = phrase("read-only replace");
    replaceRow.title = why;
    for (const el of replaceRow.querySelectorAll<HTMLInputElement | HTMLButtonElement>("input, button")) {
      el.disabled = true;
      el.title = why;
    }
  }
  const dom = make("div", { class: "sc-search", role: "search" },
    make("div", { class: "sc-row" },
      make("span", { class: "sc-field" }, field, optionsBox),
      make("span", { class: "sc-group" },
        button(iconElement("chevronLeft"), () => findPrevious(view), { class: "icon-button", title: phrase("previous"), "aria-label": phrase("previous") }),
        button(iconElement("chevronRight"), () => findNext(view), { class: "icon-button", title: phrase("next"), "aria-label": phrase("next") })),
      counter,
      make("span", { class: "sc-spacer" }),
      button(iconElement("x"), close, { class: "icon-button sc-close", title: phrase("close"), "aria-label": phrase("close") })),
    replaceRow,
  );
  dom.addEventListener("keydown", (e) => {
    if (e.key === "Escape") { e.preventDefault(); close(); return; }
    const t = modHeld(e) && e.altKey && !e.shiftKey && !(e.metaKey && e.ctrlKey) ? toggles.find((x) => x.code === e.code) : undefined;
    if (t) { e.preventDefault(); options[t.option] = !options[t.option]; commit(); }
  });

  let packing: { destroy(): void } | undefined;
  return {
    dom,
    top: true,
    mount() { packing = packed(dom); },
    destroy() { packing?.destroy(); room.disconnect(); },
    update(u: ViewUpdate) {
      // Changed from outside (⌘E, Find Next with a new selection…): the fields follow.
      for (const tr of u.transactions) {
        for (const e of tr.effects) if (e.is(setSearchQuery) && !e.value.eq(typed()) && !(sent && e.value.eq(sent))) show(e.value);
      }
      if (u.docChanged || u.selectionSet || u.transactions.some((tr) => tr.effects.some((e) => e.is(setSearchQuery)))) count();
    },
  };
}

/** The panel's look: the application's control sizes and fixed colours. */
export const searchPanelTheme = EditorView.theme({
  ".cm-panels-top": { borderBottom: "1px solid var(--line)", background: "var(--panel-2)" },
  ".sc-search": {
    padding: "8px 10px", display: "flex", flexDirection: "column", gap: "6px",
    fontFamily: "-apple-system, BlinkMacSystemFont, 'Segoe UI', system-ui, sans-serif", fontSize: "13px",
  },
  ".sc-row": { display: "flex", alignItems: "center", gap: "6px", flexWrap: "nowrap" },
  // Both fields 280 px wide when there's room, down to 120 px.
  ".sc-field": { position: "relative", display: "inline-flex", alignItems: "center", flex: "0 1 280px", minWidth: "120px" },
  ".sc-row input[type=text]": {
    font: "inherit", width: "100%", minWidth: "0", height: "26px", boxSizing: "border-box",
    padding: "3px 7px", border: "1px solid var(--line)", borderRadius: "6px", background: "var(--surface)", color: "var(--text)",
  },
  ".sc-row input[type=text]:focus": { outline: "2px solid var(--accent)", outlineOffset: "0" },
  ".sc-row input.sc-invalid": { borderColor: "var(--error)", background: "var(--error-bg)" },
  ".sc-row input.sc-invalid:focus": { outline: "2px solid var(--error)" },
  ".sc-toggles": { position: "absolute", right: "3px", top: "3px", display: "flex", gap: "1px", alignItems: "center" },
  // Compact: the count inside the field, before the options; the one in the row goes.
  ".sc-inner": { display: "none", minWidth: "0", padding: "0 4px", fontSize: "12px" },
  ".sc-search.compact .sc-inner": { display: "inline" },
  ".sc-search.compact .sc-row > .sc-count": { display: "none" },
  ".sc-row .sc-toggle": {
    height: "20px", minWidth: "23px", padding: "0 3px", border: "1px solid transparent", borderRadius: "4px",
    background: "transparent", color: "var(--muted)", fontSize: "12px", lineHeight: "18px",
    fontFamily: "ui-monospace, SFMono-Regular, Menlo, monospace",
  },
  ".sc-row .sc-toggle:hover": { background: "var(--hover-tint)", color: "var(--text)" },
  ".sc-row .sc-toggle[aria-pressed=true]": { background: "var(--accent)", borderColor: "var(--accent)", color: "white" },
  ".sc-row > .sc-count": { minWidth: "52px" },
  ".sc-count": { color: "var(--muted)", fontVariantNumeric: "tabular-nums", whiteSpace: "nowrap" },
  ".sc-count.sc-none": { color: "var(--error)" },
  ".sc-row .sc-named": { height: "26px", boxSizing: "border-box", padding: "0 10px" },
  ".sc-group": { display: "inline-flex" },
  ".sc-group button:first-child": { borderRadius: "6px 0 0 6px" },
  ".sc-group button:last-child": { borderRadius: "0 6px 6px 0", marginLeft: "-1px" },
  ".sc-spacer": { flex: "1" },
  // Tight: Replace and Replace All by their icons, the names in the tooltips.
  ".sc-named": { whiteSpace: "nowrap", flexShrink: "0" },
  ".sc-icon": { display: "none" },
  ".sc-search.tight .sc-named .sc-label": { display: "none" },
  ".sc-search.tight .sc-named .sc-icon": { display: "inline-flex" },
  // As big as the icon buttons.
  ".sc-search.tight .sc-row .sc-named": { width: "26px", padding: "0", display: "inline-flex", alignItems: "center", justifyContent: "center" },
  ".sc-search.tight .sc-named svg": { display: "block", width: "16px", height: "16px" },
  ".sc-group, .sc-row > .sc-count, .sc-close": { flexShrink: "0" },
  ".sc-row input[type=text]:disabled": { background: "var(--readonly)", color: "var(--dim)" },
});
