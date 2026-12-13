<script lang="ts">
  // A page's text, or the set's document text. Each change goes to the application, which
  // saves it shortly after typing stops. Text from outside (a new reading) replaces the
  // document only when it differs from what was typed (`live`: even while typing, as an edit
  // of only what differs, which Undo leaves alone), and starts a fresh undo history when the
  // page changes; a new `revision` (the pages moved) always replaces it.
  import { onMount, untrack } from "svelte";
  import { EditorView, keymap, highlightActiveLine, placeholder, drawSelection } from "@codemirror/view";
  import { Compartment, EditorState, Transaction, type Extension } from "@codemirror/state";
  import { defaultKeymap, history, historyKeymap } from "@codemirror/commands";
  import { openSearchPanel, search, searchKeymap } from "@codemirror/search";
  import { pageMarkers, setBreaks, type BreakToggle } from "./markers";
  import type { PageBreak } from "./api";
  import { searchPanel, searchPanelTheme } from "./searchPanel";
  import { figureIdInLine, markdownStyle, setFigures } from "./markdownStyle";
  import { forgetSpelling, spellChecking, type Speller, type WordAt } from "./spelling";
  import Menu, { type MenuItem } from "./Menu.svelte";
  import { locale, t } from "./i18n";
  import { keyUndo, typingClock } from "./undoing";
  import { plainClicks } from "./plainClick";
  import { focusKeepsScroll } from "./focusKeepsScroll";

  let {
    pageKey, text, empty, onchange, readonly = false, markers, markerHelp = "", oncursor, jump, revision = 0, figures, select, onscroll, ontag,
    spelling, breaks, breakToggle, live = false,
  }: {
    pageKey: string;
    text: string;
    empty: string;
    onchange?: (text: string) => void;
    readonly?: boolean;
    /** Shows page marker lines with this label, and keeps them whole. */
    markers?: (page: number) => string;
    /** The markers' tooltip: what they're for. */
    markerHelp?: string;
    /** The page (marker number) the cursor is in, when it changes. */
    /** The page the cursor is in, at every move and change. */
    oncursor?: (page: number) => void;
    /** Brings this line (0-based) to the top, with the cursor at its start; `n` tells
     * one request from the next. */
    jump?: { line: number; n: number } | null;
    /** Changes when the text was replaced as a whole: it's shown even while editing. */
    revision?: number;
    /** The ids of the image areas there are: a tag of another shows red. */
    figures?: string[];
    /** Selects this range (UTF-16 offsets) and shows it; `n` tells one request from the next. */
    select?: { from: number; to: number; n: number } | null;
    /** The text was scrolled (or resized). */
    onscroll?: () => void;
    /** The image tag on the cursor's line (its area's id), when the cursor moves to another. */
    /** The cursor went onto an image tag or off one; false: not taken, told again. */
    ontag?: (id: string | null) => boolean | void;
    /** Underlines misspelled words; a right-click on one offers corrections. */
    spelling?: Speller;
    /** The breaks before the pages (`[i]` before page `i + 2`), shown on the markers. */
    breaks?: PageBreak[];
    /** The markers' break toggles' words and what a click does. */
    breakToggle?: BreakToggle;
    /** Text from outside goes in even while typing, as an edit of only what differs. */
    live?: boolean;
  } = $props();

  // MARK: Spelling

  const checking = spellChecking({ check: (words) => spelling?.check(words) ?? Promise.resolve(null) });

  /** Next Unknown Word: selects the next unknown word after the selection (from the start
   * again past the last one) and shows it. False when there's none. */
  export function nextUnknown(): boolean {
    if (!view) return false;
    const word = checking.next(view);
    if (!word) return false;
    const to = word.rest?.to ?? word.to;
    view.dispatch({ selection: { anchor: word.from, head: to }, effects: EditorView.scrollIntoView(word.from, { y: "center" }) });
    view.focus();
    return true;
  }
  let spellMenu = $state<{ x: number; y: number; items: MenuItem[] } | null>(null);

  /** The menu on a misspelled word: its corrections, Learn Word and Ignore. */
  async function openSpellMenu(word: WordAt, x: number, y: number) {
    if (!spelling || !view) return;
    const speller = spelling;
    const written = word.forms[0];
    const corrections = word.rest ? [] : await speller.suggest(written).catch(() => []);
    const recheck = () => view?.dispatch({ effects: forgetSpelling.of(word.forms) });
    const items: MenuItem[] = corrections.map((c) => ({
      label: c,
      action: () => {
        if (!view || view.state.sliceDoc(word.from, word.to) !== written) return;
        view.dispatch({ changes: { from: word.from, to: word.to, insert: c }, userEvent: "input.spelling" });
        view.focus();
      },
    }));
    if (!word.rest && !items.length) items.push({ label: t("spelling-no-suggestions"), action: () => {}, disabled: true });
    items.push(
      { label: t("spelling-learn"), action: () => void speller.learn(written).then(recheck), separator: items.length > 0 },
      { label: t("spelling-ignore"), action: () => void speller.ignore(written).then(recheck) },
    );
    spellMenu = { x, y, items };
  }

  let shownSelect = 0;
  $effect(() => {
    const r = select;
    if (!view || !r || r.n === shownSelect) return;
    shownSelect = r.n;
    const length = view.state.doc.length;
    const from = Math.min(r.from, length), to = Math.min(r.to, length);
    view.dispatch({ selection: { anchor: from, head: to }, effects: EditorView.scrollIntoView(from, { y: "center" }) });
    view.focus();
  });

  /** Find & Replace (⌘F). */
  export function find() {
    if (view) openSearchPanel(view);
  }

  /** The space `scrollToLine` leaves above the line it brings to the top, in pixels. */
  const TOP_MARGIN = 8;

  /** The line (0-based) at the top of what's shown: just below the margin `scrollToLine`
   * leaves, so the line it brought to the top is the one found. */
  export function topLine(): number {
    if (!view) return 0;
    const top = view.scrollDOM.getBoundingClientRect().top - view.documentTop + TOP_MARGIN + 4;
    const block = view.lineBlockAtHeight(Math.max(top, 0));
    return view.state.doc.lineAt(block.from).number - 1;
  }

  /** Line `line`'s (0-based) top, in pixels down the scrolled content (null: no such line). */
  export function lineTop(line: number): number | null {
    if (!view || line < 0 || line >= view.state.doc.lines) return null;
    const offset = view.documentTop - view.scrollDOM.getBoundingClientRect().top + view.scrollDOM.scrollTop;
    return view.lineBlockAt(view.state.doc.line(line + 1).from).top + offset;
  }

  /** How far it's scrolled, how tall the content is and how much of it shows, in pixels. */
  export function scrollState(): { top: number; height: number; visible: number } {
    const d = view?.scrollDOM;
    return { top: d?.scrollTop ?? 0, height: d?.scrollHeight ?? 0, visible: d?.clientHeight ?? 0 };
  }

  /** Scrolled back to `top` pixels, as `scrollState` gave it. */
  export function scrollToTop(top: number) {
    if (view) view.scrollDOM.scrollTop = top;
  }

  /** Brings line `line` (0-based) to the top, without moving the cursor. */
  export function scrollToLine(line: number) {
    if (!view) return;
    const doc = view.state.doc;
    const at = doc.line(Math.min(Math.max(line + 1, 1), doc.lines)).from;
    view.dispatch({ effects: EditorView.scrollIntoView(at, { y: "start", yMargin: TOP_MARGIN }) });
  }

  /** CodeMirror's own words, in the UI's language. */
  function phrases(): Record<string, string> {
    const ids: Record<string, string> = {
      "Find": "find-find", "Replace": "find-replace-field", "next": "find-next", "previous": "find-previous",
      "No results": "find-no-results", "invalid regexp": "find-invalid", "match case": "find-match-case", "regexp": "find-regexp", "by word": "find-by-word",
      "replace": "find-replace", "replace all": "find-replace-all", "close": "close",
      "current match": "find-current", "on line": "find-on-line", "replaced $ matches": "find-replaced-count",
      "replaced match on line $": "find-replaced-on-line", "Go to line": "find-go-to-line", "go": "find-go", "read-only replace": "find-replace-read-only",
    };
    return Object.fromEntries(Object.entries(ids).map(([phrase, id]) => [phrase, t(id, { n: "$" })]));
  }

  let host: HTMLDivElement;
  let view: EditorView | undefined;
  let shownKey = "";
  let shownRevision = 0;
  let shownJump = 0;
  /** Set while the document is replaced from outside, so that isn't sent back. */
  let replacing = false;
  /** The image tag the cursor was last on. */
  let cursorTag: string | null = null;

  /** What's in the UI's language: CodeMirror's own words, the tags' hints, the page markers. */
  const wording = new Compartment();
  function worded(): Extension[] {
    return [
      EditorState.phrases.of(phrases()),
      markdownStyle(figures ? new Set(figures) : undefined, {
        missing: t("image-no-area-help"), uncaptioned: t("image-no-caption-help", { caption: t("image-area-caption") }), defaultCaption: t("image-area-caption"),
      }),
      ...(markers ? [pageMarkers(markers, markerHelp, oncursor, breakToggle)] : []),
    ];
  }

  function editorState(doc: string): EditorState {
    const extensions: Extension[] = [
      highlightActiveLine(),
      EditorView.editorAttributes.compute(["selection"], (s) => ({ class: s.selection.ranges.some((r) => !r.empty) ? "cm-selecting" : "" })),
      // The cursor and the selection drawn by CodeMirror: WebKit's own caret is a hairline,
      // hard to see on the dark background.
      drawSelection(),
      history(),
      typingClock,
      plainClicks(),
      keymap.of([
        // The typing first, then the application's changes (image areas, the whole document).
        { key: "Mod-z", run: (v) => keyUndo(v, false), preventDefault: true },
        { key: "Mod-Shift-z", run: (v) => keyUndo(v, true), preventDefault: true },
        ...searchKeymap,
        ...defaultKeymap,
        ...historyKeymap,
      ]),
      search({ top: true, createPanel: searchPanel }),
      searchPanelTheme,
      wording.of(untrack(worded)),
      EditorView.lineWrapping,
      placeholder(empty),
      ...(spelling && !readonly ? [
        checking.extension,
        EditorView.domEventHandlers({
          contextmenu: (e, v) => {
            const at = v.posAtCoords({ x: e.clientX, y: e.clientY });
            const word = at === null ? null : checking.wordAt(v, at);
            if (!word) return false;
            e.preventDefault();
            void openSpellMenu(word, e.clientX, e.clientY);
            return true;
          },
        }),
      ] : []),
      EditorState.readOnly.of(readonly),
      EditorView.editable.of(!readonly),
      // The webview's own spellchecker stays off: spelling comes from the spelling helper.
      EditorView.contentAttributes.of({ spellcheck: "false", autocorrect: "off", autocapitalize: "off" }),
      EditorView.updateListener.of((u) => {
        if (u.docChanged && !replacing) onchange?.(u.state.doc.toString());
        if (u.selectionSet && ontag) {
          const line = u.state.doc.lineAt(u.state.selection.main.head).text;
          const id = figureIdInLine(line);
          if (id !== cursorTag && ontag(id) !== false) cursorTag = id;
        }
      }),
      EditorView.theme({
        "&": { height: "100%", background: readonly ? "var(--readonly)" : "var(--bg)", color: "var(--text)" },
        "&.cm-focused": { outline: "none" },
        // Monospace, so spacing and columns in the text show as they are.
        ".cm-scroller": {
          fontFamily: 'ui-monospace, "SF Mono", Menlo, Consolas, "DejaVu Sans Mono", monospace',
          fontSize: "13.5px",
          lineHeight: "1.6",
          cursor: "text",
        },
        // The sides' room is the lines' own, not the content's: the drawn selection measures from
        // the lines' padding, so its rows then line up with the text.
        ".cm-content": { padding: "14px 0", userSelect: "text", cursor: "text" },
        ".cm-line": { padding: "0 18px" },
        // A 2-pixel cursor in the accent's colour, plain to see in light and dark.
        ".cm-cursor, .cm-dropCursor": { borderLeft: "2px solid var(--accent-text)", marginLeft: "-1px" },
        ".cm-selectionBackground": { background: "var(--text-selection-blurred)" },
        "&.cm-focused > .cm-scroller > .cm-selectionLayer .cm-selectionBackground": { background: "var(--text-selection)" },
        // Over the lines, not under them, so lines with a background of their own (the page
        // markers) show it too; it's see-through, so the text reads through it.
        ".cm-selectionLayer": { zIndex: "1 !important", pointerEvents: "none" },
        // While something is selected, the selection alone is shown: no active line under it.
        "&.cm-selecting .cm-activeLine": { backgroundColor: "transparent" },
        ".cm-activeLine": { backgroundColor: readonly ? "transparent" : "var(--active-line)" },
        ".cm-placeholder": { color: "var(--dim)" },
        ".cm-page-marker": { color: "var(--dim)", fontFamily: "-apple-system, system-ui, sans-serif", fontSize: "12px",
          letterSpacing: "0.02em", userSelect: "none", display: "inline-flex", alignItems: "center", gap: "8px" },
        // The break's toggle: "↪ continues" in the accent's colours, "¶ break" plain; a guessed
        // one dashed, as it's the application's guess until set.
        ".cm-page-break": { font: "inherit", fontSize: "11px", lineHeight: "16px", padding: "0 7px", borderRadius: "9px",
          border: "1px solid var(--line)", background: "var(--surface)", color: "var(--muted)", cursor: "pointer" },
        ".cm-page-break.continues": { borderColor: "var(--accent)", background: "var(--accent-soft)", color: "var(--accent-text)" },
        ".cm-page-break.guessed": { borderStyle: "dashed" },
        ".cm-page-break:hover": { borderStyle: "solid", borderColor: "var(--accent)" },
        ".cm-panels": { background: "var(--panel-2)", color: "inherit" },
        ".cm-page-marker-line": { textAlign: "center", backgroundColor: "var(--sidebar)" },
      }),
    ];
    return EditorState.create({ doc, extensions });
  }

  /** The markers show `breaks`. */
  function giveBreaks() {
    if (view && breaks) view.dispatch({ effects: setBreaks.of(breaks) });
  }

  $effect(() => {
    void breaks;
    untrack(giveBreaks);
  });

  /** Text from outside put in as an edit of only what differs from what's shown: the cursor,
   * the scroll and the undo history of the typing stay. */
  function patch(incoming: string) {
    if (!view) return;
    const current = view.state.doc.toString();
    let start = 0;
    while (start < current.length && start < incoming.length && current[start] === incoming[start]) start++;
    let end = 0;
    while (end < current.length - start && end < incoming.length - start &&
      current[current.length - 1 - end] === incoming[incoming.length - 1 - end]) end++;
    replacing = true;
    view.dispatch({
      changes: { from: start, to: current.length - end, insert: incoming.slice(start, incoming.length - end) },
      // Not held back by the markers' protection: this is the application's text.
      filter: false,
      annotations: Transaction.addToHistory.of(false),
    });
    replacing = false;
  }

  /** The whole text replaced from outside, the cursor kept where it was if it still fits. */
  function replace(incoming: string, fresh: boolean) {
    if (!view) return;
    const head = Math.min(view.state.selection.main.head, incoming.length);
    replacing = true;
    if (fresh) {
      const scroll = view.scrollDOM.scrollTop;
      view.setState(editorState(incoming));
      view.dispatch({ selection: { anchor: head } });
      view.scrollDOM.scrollTop = scroll;
    } else {
      // Not held back by the markers' protection: this is the application's text.
      view.dispatch({ changes: { from: 0, to: view.state.doc.length, insert: incoming }, filter: false });
    }
    replacing = false;
  }

  $effect(() => {
    const key = pageKey, incoming = text, rev = revision;
    if (!view) return;
    if (key !== shownKey) {
      shownKey = key;
      shownRevision = rev;
      view.setState(editorState(incoming));
      untrack(giveBreaks);
    } else if (rev !== shownRevision) {
      shownRevision = rev;
      if (incoming !== view.state.doc.toString()) { replace(incoming, true); untrack(giveBreaks); }
    } else if (incoming !== view.state.doc.toString()) {
      if (untrack(() => live)) patch(incoming);
      else if (!view.hasFocus) replace(incoming, false);
    }
  });

  function goTo(j: { line: number; n: number } | null | undefined) {
    if (!view || !j || j.n === shownJump) return;
    shownJump = j.n;
    const doc = view.state.doc;
    const line = doc.line(Math.min(Math.max(j.line + 1, 1), doc.lines));
    view.dispatch({ selection: { anchor: line.from }, effects: EditorView.scrollIntoView(line.from, { y: "start", yMargin: 8 }) });
    if (!readonly) view.focus();
  }

  $effect(() => goTo(jump));

  /** The UI's language changed: the words in the editor follow. */
  let shownLocale = untrack(locale);
  $effect(() => {
    const l = locale();
    if (!view || l === shownLocale) return;
    shownLocale = l;
    view.dispatch({ effects: wording.reconfigure(untrack(worded)) });
    untrack(giveBreaks);
  });

  /** The areas there are: a tag's look follows as areas are drawn and removed. */
  let shownFigures = "";
  $effect(() => {
    const list = figures ? [...figures].sort().join(" ") : null;
    if (!view || list === shownFigures) return;
    shownFigures = list ?? "";
    view.dispatch({ effects: setFigures.of(figures ? new Set(figures) : undefined) });
  });

  onMount(() => {
    shownKey = pageKey;
    shownRevision = revision;
    view = new EditorView({ parent: host, state: editorState(text) });
    // A click placing the cursor (or anything focusing the text) never scrolls it.
    focusKeepsScroll(view.contentDOM);
    giveBreaks();
    goTo(jump);
    const scrolled = () => onscroll?.();
    view.scrollDOM.addEventListener("scroll", scrolled, { passive: true });
    const resized = new ResizeObserver(scrolled);
    resized.observe(view.scrollDOM);
    return () => { resized.disconnect(); view?.destroy(); };
  });
</script>

<div class="editor" bind:this={host}></div>
{#if spellMenu}
  <Menu x={spellMenu.x} y={spellMenu.y} items={spellMenu.items} onclose={() => (spellMenu = null)} />
{/if}

<style>
  /* CodeMirror's own layers (its panels are z-index 300) stay inside the editor. */
  .editor { position: absolute; inset: 0; isolation: isolate; }
</style>
