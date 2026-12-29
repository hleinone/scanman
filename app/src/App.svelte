<script lang="ts">
  // The window: sets on the left, the chosen set's pages next to them, and the chosen page's
  // scan, check and text. All state lives in the application; this asks for its view models
  // again whenever an event says something changed.
  import { onMount, tick, untrack } from "svelte";
  import Icon, { isIconName } from "./lib/Icon.svelte";
  import { listen } from "@tauri-apps/api/event";
  import { getCurrentWebview, type DragDropEvent } from "@tauri-apps/api/webview";
  import {
    api, isAppError, onEvent, pageImageUrl,
    type AppError, type AppEvent, type BreakAction, type DocumentView, type LanguageChoice, type PageDetail,
    type PageRow, type Quad, type AreaAction, type ImportingView, type ReadingView, type ScanPlace, type ScannerView, type SetId, type SetRow, type SetView, type TextAction,
    type UpdateView,
  } from "./lib/api";
  import { errorMessage, languageName, locale, megabytes, t, tip } from "./lib/i18n";
  import { menuKey, modHeld, onMac, shortcut } from "./lib/shortcuts";
  import { statusText } from "./lib/issues";
  import { holdPointer, releasePointer } from "./lib/dragging";
  import Dialog from "./lib/Dialog.svelte";
  import IssueList from "./lib/IssueList.svelte";
  import LanguagePicker from "./lib/LanguagePicker.svelte";
  import ManageLanguages from "./lib/ManageLanguages.svelte";
  import Settings from "./lib/Settings.svelte";
  import About from "./lib/About.svelte";
  import UpdateSheet from "./lib/UpdateSheet.svelte";
  import Working from "./lib/Working.svelte";
  import Menu, { type MenuItem } from "./lib/Menu.svelte";
  import type { Speller } from "./lib/spelling";
  import PageList from "./lib/PageList.svelte";
  import AddPage from "./lib/AddPage.svelte";
  import ScanView from "./lib/ScanView.svelte";
  import Sidebar from "./lib/Sidebar.svelte";
  import StatusIcon from "./lib/StatusIcon.svelte";
  import TextEditor from "./lib/TextEditor.svelte";
  import GapFiller from "./lib/GapFiller.svelte";
  import Preview from "./lib/Preview.svelte";
  import AiRun from "./lib/AiRun.svelte";
  import DetailsSheet from "./lib/DetailsSheet.svelte";
  import ExportDialog from "./lib/ExportDialog.svelte";
  import { follow, readingLine, scrolledTo } from "./lib/scrollSync";
  import { MOST_LAYERS, spread } from "./lib/stacking";
  import * as gaps from "./lib/gaps";
  import { markerLineOf, pageSections, withMarkers, type BreakToggle } from "./lib/markers";
  import { packed } from "./lib/packed";
  import { editorOf, isField, keyAppUndo, menuUndo, noteAppChange, setAppHistory, undoTarget } from "./lib/undoing";
  import { openSearchPanel } from "@codemirror/search";

  let sets = $state<SetRow[]>([]);
  let languages = $state<LanguageChoice[]>([]);
  let current = $state<SetView | null>(null);
  let selected = $state<string | null>(null);
  let extra = $state<string[]>([]);
  let detail = $state<PageDetail | null>(null);
  let scanner = $state<ScannerView | null>(null);
  let reading = $state<ReadingView | null>(null);
  /** A PDF's pages being imported. */
  let importing = $state<ImportingView | null>(null);
  let errors = $state<(AppError & { id: number })[]>([]);
  let menu = $state<{ x: number; y: number; items: MenuItem[] } | null>(null);

  type DialogState =
    | { kind: "newSet"; name: string; language: string }
    | { kind: "renameSet"; set: SetRow; name: string }
    | { kind: "deleteSet"; set: SetRow }
    | { kind: "deleteSets"; sets: SetRow[] }
    | { kind: "removePages"; pages: PageRow[] }
    | { kind: "rescan"; page: PageRow }
    | { kind: "readAgain"; pages: PageRow[]; typed: PageRow[] }
    | { kind: "improve"; pages: PageRow[]; typed: PageRow[] }
    | { kind: "areaUnsaved" }
    | { kind: "sharedThere"; path: string; name: string; here: string | null; inFile: string | null };
  let dialog = $state<DialogState | null>(null);
  let settingsOpen = $state(false);
  let aboutOpen = $state(false);
  /** A new version found without asking, told of in the sidebar until Later. */
  let update = $state<UpdateView | null>(null);
  /** Check for Updates…, or the sidebar's Update… (`found`). */
  let updating = $state<{ found: UpdateView | null } | null>(null);
  /** The scan pane's share of the page view's width (the text pane has the rest). */
  let split = $state(0.5);
  let pageView = $state<HTMLDivElement>();
  let splitting = $state(false);
  /** Neither pane gets narrower than this. */
  const MIN_PANE = 280;

  function clampSplit(value: number): number {
    const width = pageView?.clientWidth ?? 0;
    const min = width > 2 * MIN_PANE ? MIN_PANE / width : 0.5;
    return Math.min(1 - min, Math.max(min, value));
  }

  function splitDown(e: PointerEvent) {
    if (e.button !== 0) return;
    e.preventDefault();
    (e.currentTarget as HTMLElement).setPointerCapture(e.pointerId);
    splitting = true;
    holdPointer("col-resize");
  }

  function splitMove(e: PointerEvent) {
    if (!splitting || !pageView) return;
    const r = pageView.getBoundingClientRect();
    split = clampSplit((e.clientX - r.left) / r.width);
  }

  function splitUp() {
    if (!splitting) return;
    releasePointer();
    splitting = false;
    void run(() => api.setSplit(split));
  }

  function resetSplit() {
    split = 0.5;
    void run(() => api.setSplit(split));
  }

  /** Fill Gaps: the page and the text being filled. */
  let filling = $state<{ page: PageDetail; text: string } | null>(null);

  /** The page shown in each set, to come back to it. */
  const shownPages = new Map<SetId, string>();

  // MARK: The document

  /** The set's document: its pages' texts, each after its page marker, edited in one editor. */
  let doc = $state<{ set: SetId; view: DocumentView } | null>(null);
  /** Goes up when the pages moved, came or went: the editor shows the text anew. */
  let docRevision = $state(0);
  /** The document text as last typed (the editor's), to find page markers in. */
  let docText = $state("");
  /** Each page's text as the editor last had it, to send only the pages typed in. */
  let shownSections: string[] = [];
  /** When each page was last typed in (a count): a document asked for before that keeps
   * what was typed. */
  let typings = 0;
  const typedAt = new Map<string, number>();
  /** The page the editor's cursor (or the text's reading line) is in, shown in the scan pane:
   * the list's selection follows it, and choosing a page in the list goes to its place. */
  let followed: string | null = null;
  /** Until then the text was scrolled to a page chosen in the list: the scan doesn't follow. */
  let heldUntil = 0;
  // Only the user picks the page from the text: by scrolling it, or by typing or moving the
  // cursor in it. What the application does to the text (a page read again, Mark Checked,
  // Improve with AI, a reload) never does.
  /** When the user last scrolled the text, and moved the cursor or typed in it; and what the
   * pointer held down there is doing (the scroll bar, or the cursor). */
  let scrolledAt = -Infinity, cursorAt = -Infinity;
  let textPointer: "scroll" | "cursor" | null = null;
  const RECENT = 800;
  const userScrolls = () => textPointer === "scroll" || performance.now() - scrolledAt < RECENT;
  const userMovesCursor = () => textPointer === "cursor" || performance.now() - cursorAt < RECENT;
  /** Where the text was scrolled to when last followed: which way the user scrolls. */
  let followedTop = 0;
  function textScrolled() {
    scrolledAt = performance.now();
  }
  /** The cursor picks the page: it stays until the user scrolls the text again. */
  function cursorMoved() {
    cursorAt = performance.now();
    scrolledAt = -Infinity;
  }
  function textKey(e: KeyboardEvent) {
    // A shortcut is a command, not typing.
    if (!e.metaKey && !e.ctrlKey) cursorMoved();
  }
  function textPointerDown(e: PointerEvent) {
    // The scroll bar belongs to the scroller itself; the text is inside it.
    const scroller = (e.target as HTMLElement).classList?.contains("cm-scroller");
    textPointer = scroller ? "scroll" : "cursor";
    // A click in the text leaves the several pages for the one it's in.
    if (!scroller && extra.length) extra = [];
    if (scroller) textScrolled(); else cursorMoved();
  }
  function textPointerUp() {
    if (textPointer === "scroll") textScrolled();
    else if (textPointer === "cursor") cursorMoved();
    textPointer = null;
  }
  let documentEditor = $state<TextEditor>();
  let preview = $state<Preview>();
  /** The document shown as exported (the text stays open underneath), and from which page. */
  let showPreview = $state(false);
  let previewStart = $state(1);

  /** Where the text was scrolled when the preview opened, in pixels. */
  let textTopAtPreview = 0;

  /** Opens or closes the preview. Neither moves the scan: opening it shows the text's top
   * page, and closing it, unless the preview was scrolled, leaves the text where it was. */
  async function togglePreview() {
    if (!showPreview) {
      textTopAtPreview = documentEditor?.scrollState().top ?? 0;
      previewStart = pageAtTop();
      showPreview = true;
    } else {
      const page = preview?.movedPage() ?? null;
      showPreview = false;
      await tick();
      heldUntil = performance.now() + 400;
      if (page === null) documentEditor?.scrollToTop(textTopAtPreview);
      else scrollToPage(page);
    }
  }

  /** The page whose section is at the top of the text. */
  function pageAtTop(): number {
    const line = documentEditor?.topLine() ?? 0;
    const lines = docText.split("\n");
    for (let i = Math.min(line, lines.length - 1); i >= 0; i--) {
      const m = /^\uE000(\d+)/.exec(lines[i]);
      if (m) return parseInt(m[1], 10);
    }
    return 1;
  }

  /** The Details sheet is open. */
  let showDetails = $state(false);
  /** The sets the export dialog is open for. */
  let exportOpen = $state<SetId[] | null>(null);
  /** More sets selected in the sidebar, besides the one open. */
  let extraSets = $state<SetId[]>([]);
  let pageScan = $state<ScanView>();
  /** Page Area is open in the page's scan view: its button in the page bar is pressed. */
  let pageAreaEditing = $state(false);

  /** Leaving Page Area another way than Done (a click outside the scan, or Esc): with changes,
   * asked whether to save them; without, it just closes. */
  function leaveArea() {
    if (pageScan?.hasAreaChanges()) dialog = { kind: "areaUnsaved" };
    else pageScan?.cancelEditing();
  }

  // While Page Area is edited, a click outside the scan's pane (the documents, the pages, the
  // text) only asks whether to keep the changes; the click itself does nothing else.
  $effect(() => {
    if (!pageAreaEditing) return;
    const outside = (e: Event) =>
      e.target instanceof Element && !e.target.closest(".scan-pane, .backdrop, .menu, .cover");
    const block = (e: Event) => {
      if (!outside(e)) return;
      e.preventDefault();
      e.stopPropagation();
      // The rest of the click that asked does nothing either.
      if (e.type === "pointerdown" && !dialog) leaveArea();
    };
    // The arrow keys in the pages list would show another page.
    const arrows = (e: KeyboardEvent) => {
      if ((e.key === "ArrowUp" || e.key === "ArrowDown") && e.target instanceof Element && e.target.closest(".pages")) block(e);
    };
    window.addEventListener("keydown", arrows, true);
    const types = ["pointerdown", "mousedown", "click", "dblclick", "auxclick", "contextmenu"];
    for (const type of types) window.addEventListener(type, block, true);
    return () => {
      window.removeEventListener("keydown", arrows, true);
      for (const type of types) window.removeEventListener(type, block, true);
    };
  });

  /** How the page's area was found, for the Page Area button's tooltip. */
  function fitText(fit: PageDetail["fit"]): string {
    return t(fit === "paper" ? "page-area-paper" : fit === "text" ? "page-area-text" : fit === "hand" ? "page-area-hand"
      : fit === "whole" ? "page-area-whole" : "page-area-not-yet");
  }
  /** Add Image Area is on, and can be (the page is shown with its areas). */
  let pageDrawing = $state(false), pageDrawable = $state(false);

  /** The document asked for again shortly, after the pages' texts, order or breaks changed. */
  let docTimer: ReturnType<typeof setTimeout> | undefined;
  function reloadDocument(after = 120) {
    clearTimeout(docTimer);
    docTimer = setTimeout(() => void run(loadDocument), after);
  }

  /** The document from the application. Pages typed in since it was asked for keep what was
   * typed; the rest goes into the editor as it is, even while typing elsewhere. */
  async function loadDocument() {
    if (!current) { doc = null; return; }
    const set = current.id;
    const asked = typings;
    const view = await api.document(set);
    if (current?.id !== set) return;
    const samePages = doc?.set === set && doc.view.pages.join() === view.pages.join();
    let text = view.text;
    if (samePages) {
      const incoming = pageSections(view.text, view.pages.length);
      const mine = pageSections(docText, view.pages.length);
      text = withMarkers(view.pages.map((id, i) => ((typedAt.get(id) ?? 0) > asked ? mine[i] : incoming[i])));
    } else {
      docRevision++;
    }
    doc = { set, view: { ...view, text } };
    docText = text;
    shownSections = pageSections(text, view.pages.length);
    refreshPlaces(true);
  }

  /** Typed in the document: the pages typed in get their new text. */
  function typed(text: string) {
    const d = doc;
    if (!d) return;
    docText = text;
    refreshPlaces();
    const sections = pageSections(text, d.view.pages.length);
    d.view.pages.forEach((id, i) => {
      if (sections[i] === shownSections[i]) return;
      typedAt.set(id, ++typings);
      void run(() => api.editPageText(d.set, id, sections[i]));
    });
    shownSections = sections;
    // Once typing rests: the breaks guessed anew from what was typed.
    reloadDocument(1000);
  }

  /** The markers' break toggles: "↪ continues" or "¶ break", guessed until set. */
  const breakToggle: BreakToggle = {
    words: (continues, set) => ({
      label: t(continues ? "break-continues" : "break-breaks"),
      help: t(continues ? "break-continues-help" : "break-breaks-help") + "\n" + (set ? t("break-set-help", { keys: shortcut("Mod+Z") }) : t("break-guessed-help")),
    }),
    toggle: (page, continues) => {
      const d = doc;
      const id = d?.view.pages[page - 1];
      if (!d || !id) return;
      noteAppChange();
      void run(() => api.setPageBreak(d.set, id, continues));
    },
  };

  // MARK: Image areas

  /** The image area selected: on the scan, by the text cursor on its tag, or in the preview. */
  let selectedArea = $state<string | null>(null);
  /** A tag in the text without an area, the cursor on it: the next area drawn gets its id. */
  let waitingTag: string | null = null;

  const scanView = () => pageScan;

  $effect(() => {
    // Another page shown: an area of the page before isn't selected any more.
    const d = detail;
    if (d && d.id === selected && selectedArea && !d.areas.some((a) => a.id === selectedArea)) selectedArea = null;
  });

  /** The text cursor went onto an image tag (or off one): its area is selected and its page
   * shown; a tag without an area waits for one to be drawn on the scan. */
  function textTag(id: string | null): boolean {
    if (!userMovesCursor()) return false;
    tagAtCursor(id);
    return true;
  }

  function tagAtCursor(id: string | null) {
    const page = id ? areaPage(id) : null;
    waitingTag = id && !page ? id : null;
    if (waitingTag) scanView()?.startDrawing();
    else scanView()?.cancelDrawing();
    selectedArea = page ? id : null;
    if (page && page !== selected) showPage(page);
  }

  /** The page area `id` is on. */
  function areaPage(id: string): string | null {
    if (detail?.areas.some((a) => a.id === id)) return detail.id;
    return doc?.view.figures.find((f) => f.id === id)?.page ?? null;
  }

  function showPage(id: string) {
    const number = doc ? doc.view.pages.indexOf(id) + 1 : 0;
    if (number) cursorPage(number);
    else { selected = id; extra = []; }
  }

  async function areaDrawn(quad: Quad | null) {
    const d = detail, tag = waitingTag;
    waitingTag = null;
    if (!quad || !d) return;
    await run(async () => { selectedArea = await api.addFigure(d.set, d.id, quad, tag, t("image-area-caption")); });
  }

  // MARK: The scan following the document text

  /** Where each block of the document text starts on its page's scan (from the application). */
  let places: ScanPlace[] = [];
  let placesTimer: ReturnType<typeof setTimeout> | undefined;
  /** Asks for the places again once the text has rested a moment (now: at once). */
  function refreshPlaces(now = false) {
    clearTimeout(placesTimer);
    const set = doc?.set;
    if (!set) return;
    placesTimer = setTimeout(async () => {
      try {
        const found = await api.scanPlaces(set, docText);
        if (doc?.set === set) places = found;
      } catch {
        places = [];
      }
    }, now ? 0 : 700);
  }

  let pageTimer: ReturnType<typeof setTimeout> | undefined;
  /** The text scrolled: the scan shows the reading line's page, at its place. (The preview
   * shows its page, `onpage`.) */
  function syncScan() {
    const source = documentEditor;
    if (showPreview || pageAreaEditing || !doc || !source || !places.length || performance.now() < heldUntil) return;
    const { top, height, visible } = source.scrollState();
    const delta = top - followedTop;
    followedTop = top;
    if (!userScrolls()) return;
    const at = readingLine(top, height, visible);
    const found = follow(places, (line) => source.lineTop(line), top + at * visible, height);
    if (!found) return;
    // Only the way the text is scrolled: down never back to an earlier page, up never on.
    const shown = doc.view.pages.indexOf(followed ?? selected ?? "") + 1;
    if (scrolledTo(shown, found.page, delta) !== found.page) return;
    const id = doc.view.pages[found.page - 1];
    if (id && id !== followed) {
      // Another page: once the scrolling slows down, so pages flown past aren't loaded.
      clearTimeout(pageTimer);
      pageTimer = setTimeout(() => { pageScan?.follow(found.y, at, false); cursorPage(found.page); }, 120);
      return;
    }
    clearTimeout(pageTimer);
    pageScan?.follow(found.y, at);
  }

  $effect(() => {
    // Another set: its document.
    if (current && doc?.set !== current.id) reloadDocument(0);
  });

  /** Brings page `number`'s marker (the start for page 1) to the top of the text. */
  function scrollToPage(number: number) {
    if (showPreview) { preview?.scrollToPage(number); return; }
    const line = markerLineOf(docText.split("\n"), number);
    if (line !== null) documentEditor?.scrollToLine(line);
  }

  /** Scrolls the text to page `id`'s place, the cursor left where it is. */
  function jumpTo(id: string) {
    if (!doc) return;
    const number = doc.view.pages.indexOf(id) + 1;
    followed = id;
    if (!number) return;
    heldUntil = performance.now() + 400;
    scrollToPage(number);
  }

  /** The text cursor is in marker `number`'s section (told at every move and change): when
   * the user typed or moved it, the scan shows that page. */
  function textCursorPage(number: number) {
    if (userMovesCursor()) cursorPage(number);
  }

  /** The cursor (or the reading line) went into marker `number`'s section: the scan shows
   * that page. */
  function cursorPage(number: number) {
    // Not while Page Area is edited: another page shown would close it.
    if (pageAreaEditing) return;
    const id = doc?.view.pages[number - 1];
    if (!id || !current?.pages.some((p) => p.id === id)) return;
    followed = id;
    if (selected === id && !extra.length) return;
    selected = id;
    extra = [];
  }

  $effect(() => {
    // Another page chosen: Page Area closes without saving. Only Done (or Save, when asked)
    // saves the area, as the pages are then read again.
    void selected;
    untrack(() => pageScan?.cancelEditing());
  });

  $effect(() => {
    // A page chosen in the list: the text goes to its place.
    if (selected && selected !== followed && doc?.set === current?.id) jumpTo(selected);
  });

  function appChange(change: (set: SetId) => Promise<void>) {
    if (current) { const set = current.id; void run(() => change(set)); }
  }

  // MARK: Edit > Undo and Redo

  /** The application's changes, by name: Edit > Undo's and Redo's strings. */
  const changeNames: Record<AreaAction | BreakAction | TextAction, string> = {
    add: "image-area-%-add", change: "image-area-%-change", fit: "image-area-%-fit", remove: "image-area-%-remove",
    join: "breaks-%-join", keep: "breaks-%-keep", improve: "ai-%-improve",
  };

  /** Bumped when the focus or the typing changes: Undo's name may follow. */
  let focusChanged = $state(0);
  let undoNamed = "";
  $effect(() => {
    void focusChanged;
    const { undo: undoing, redo: redoing } = undoTarget();
    const name = (which: "undo" | "redo", target: "own" | "app", action: AreaAction | BreakAction | TextAction | null | undefined) =>
      target === "app" && action ? t(changeNames[action].replace("%", which)) : t(`edit-${which}`);
    const names = [name("undo", undoing, current?.undo), name("redo", redoing, current?.redo)];
    if (names.join("\n") === undoNamed) return;
    undoNamed = names.join("\n");
    void api.nameUndo(names[0], names[1]).catch(() => {});
  });

  /** The menu bar's items, by id; each one's words are `menu-<id>`. */
  const MENU_ITEMS = [
    "about", "check-updates", "settings", "services", "hide", "hide-others", "show-all", "quit",
    "file", "new-set", "import-shared", "scan-page", "import-files", "export", "share", "close-window", "edit", "undo", "redo", "cut", "copy", "paste", "select-all", "find", "spelling", "next-unknown-word",
    "view", "fullscreen", "full-screen", "exit", "window", "minimize", "zoom", "bring-all-to-front", "help", "website",
  ];
  // The menu bar follows the UI's language; `{app}` is filled in with the application's name.
  $effect(() => {
    const words = Object.fromEntries(MENU_ITEMS.map((id) => [id, t(`menu-${id}`, { app: "{app}" })]));
    void api.setMenus(words).catch(() => {});
  });

  /** Whether a sheet or dialog is over the window: its fields undo their own typing only. */
  const covered = () => !!(dialog || menu || settingsOpen || aboutOpen || updating || manager || filling || showDetails || exportOpen || working);

  setAppHistory({
    undo: () => { if (current?.undo && !covered()) appChange(api.undo); },
    redo: () => { if (current?.redo && !covered()) appChange(api.redo); },
  });

  /** The text shown: the document's, or none (the preview). */
  const shownEditor = () => (showPreview ? undefined : documentEditor);

  /** Next Unknown Word (⌘;): in the text shown, the next word the spelling doesn't know. */
  function nextUnknownWord() {
    if (covered()) return;
    shownEditor()?.nextUnknown();
  }

  /** Edit > Find: in the text with the focus, else the one shown. */
  function findHere() {
    const view = editorOf(document.activeElement);
    if (view) { openSearchPanel(view); return; }
    if (covered()) return;
    shownEditor()?.find();
  }

  // MARK: Errors

  let errorIds = 0;
  function report(e: unknown) {
    const error: AppError = isAppError(e) ? e : { code: "library", page: null, detail: String(e) };
    console.error(error);
    // The same error again isn't shown twice.
    if (errors.some((x) => x.code === error.code && x.page === error.page && x.detail === error.detail)) return;
    errors = [...errors.slice(-3), { ...error, id: ++errorIds }];
  }

  function errorText(e: AppError): string {
    const message = errorMessage(e);
    return e.page ? t("error-on-page", { number: e.page, message }) : message;
  }

  async function run(action: () => Promise<unknown>) {
    try { await action(); } catch (e) { report(e); }
  }

  /** Spelling for a page's text (`page`) or the set's document text (null). A check that
   * fails marks nothing; Learn Word and Ignore say why they failed. */
  function speller(set: string, page: string | null): Speller {
    return {
      check: (words) => api.checkSpelling(set, page, words)
        .then((r) => (r.language === null ? null : r.unknown))
        .catch((e) => { console.error(e); return null; }),
      suggest: (word) => api.spellingSuggestions(set, page, word),
      learn: (word) => run(() => api.learnWord(set, page, word)).then(() => {}),
      ignore: (word) => run(() => api.ignoreWord(set, word)).then(() => {}),
    };
  }

  // MARK: Loading view models

  async function loadSets() {
    sets = await api.sets();
    extraSets = extraSets.filter((id) => id !== current?.id && sets.some((s) => s.id === id));
  }

  async function loadLanguages() {
    languages = await api.languages();
  }

  async function openSet(id: SetId | null) {
    await api.flushDrafts();
    doc = null;
    showPreview = false;
    followed = null;
    typedAt.clear();
    if (id === null) { current = null; selected = null; extra = []; return; }
    const view = await api.openSet(id);
    current = view;
    extra = [];
    extraSets = extraSets.filter((x) => x !== id);
    selected = shownPages.get(id) ?? view.pages[0]?.id ?? null;
    if (!view.pages.some((p) => p.id === selected)) selected = view.pages[0]?.id ?? null;
  }

  async function reloadSet() {
    if (!current) return;
    const id = current.id;
    const view = await api.setView(id);
    if (current?.id !== id) return;
    const old = current.pages.findIndex((p) => p.id === selected);
    current = view;
    extra = extra.filter((x) => view.pages.some((p) => p.id === x));
    if (!view.pages.some((p) => p.id === selected)) {
      // The shown page went: show the one that took its place.
      selected = view.pages[Math.min(Math.max(old, 0), view.pages.length - 1)]?.id ?? null;
    }
  }

  async function loadDetail() {
    if (!current || !selected) { detail = null; return; }
    const set = current.id, page = selected;
    try {
      const d = await api.page(set, page);
      if (current?.id === set && selected === page) {
        detail = d;
      }
    } catch (e) {
      if (!(isAppError(e) && e.code === "noPage")) report(e);
    }
  }

  $effect(() => {
    // A new page shown: remember it and load it.
    if (current && selected) shownPages.set(current.id, selected);
    selected;
    void loadDetail();
  });

  function handle(e: AppEvent) {
    switch (e.type) {
      case "library":
        void run(loadSets);
        break;
      case "set":
        void run(loadSets);
        if (e.set === current?.id) { void run(reloadSet); reloadDocument(); }
        break;
      case "page":
        if (e.set === current?.id && e.page === selected) void loadDetail();
        if (e.set === current?.id) reloadDocument();
        break;
      case "document":
        if (e.set === current?.id) {
          reloadDocument();
          void loadDetail();
        }
        break;
      case "improving":
        if (detail && e.set === detail.set && e.page === detail.id && detail.improving !== null) detail.improving = e.chars;
        break;
      case "scanned":
        if (e.set === current?.id) {
          void run(async () => {
            await reloadSet();
            if (e.select && !pageAreaEditing) { selected = e.page; extra = []; }
          });
          reloadDocument();
        }
        if (e.page === selected) void loadDetail();
        break;
      case "scanner": {
        const { type: _, ...view } = e;
        scanner = view;
        break;
      }
      case "reading": {
        const { type: _, ...view } = e;
        reading = view;
        void run(loadLanguages);
        break;
      }
      case "importing":
        importing = e.total ? { done: e.done, total: e.total } : null;
        break;
      case "error": {
        const { type: _, ...error } = e;
        report(error);
        break;
      }
    }
  }

  onMount(() => {
    const unlisten = onEvent(handle);
    void run(async () => {
      [sets, languages, scanner, reading, split] = await Promise.all([api.sets(), api.languages(), api.scanner(), api.reading(), api.split()]);
      if (sets.length) await openSet(sets[0].id);
      ready = true;
      void api.started();
      // No language packs yet: start with them, the UI's language ticked.
      if (!downloaded.length && !reading?.waiting.some((w) => w.downloading !== null)) {
        manager = { preselect: [languages.some((l) => l.tag === locale()) ? locale() : "en"] };
      }
    });
    const menuEvents = listen<string>("scanman-menu", (e) => menuAction(e.payload));
    // Rust knows when it's time to look for a new version (once a day, if at all).
    const lookForUpdate = () => void api.checkUpdateDaily().then((u) => { if (u) update = u; });
    lookForUpdate();
    const updateTimer = setInterval(lookForUpdate, 3_600_000);
    const openedEvents = listen("scanman-opened", takeOpened);
    void openedEvents.then(takeOpened);
    const drops = getCurrentWebview().onDragDropEvent((e) => fileDrag(e.payload));
    return () => {
      clearInterval(updateTimer);
      void unlisten.then((f) => f());
      void menuEvents.then((f) => f());
      void openedEvents.then((f) => f());
      void drops.then((f) => f());
    };
  });

  // MARK: Actions

  /** The last menu item done from the keyboard (Windows and Linux), so the menu bar's own
   *  shortcut, should it come through too, doesn't do it again. */
  let keyed = { id: "", at: 0 };

  /** A menu bar item chosen, or its shortcut pressed. */
  function menuAction(id: string, fromKey = false) {
    if (fromKey) keyed = { id, at: performance.now() };
    else if (keyed.id === id && performance.now() - keyed.at < 500) return;
    if (id === "settings") settingsOpen = true;
    if (id === "about") aboutOpen = true;
    if (id === "check-updates" && !covered()) updating = { found: null };
    if (id === "new-set" && !covered()) void newSet();
    if (id === "scan-page" && current && !covered()) scan();
    if (id === "import-files" && current && !covered()) void chooseFiles();
    if (id === "export" && !covered()) exportChosen();
    if (id === "share" && current && !manySets && !covered()) void shareSet(current.id, current.name);
    if (id === "import-shared" && !covered()) void chooseShared();
    if (id === "undo" || id === "redo") menuUndo(id === "redo");
    if (id === "find") findHere();
    if (id === "next-unknown-word") nextUnknownWord();
    if (id === "full-screen") void run(() => api.toggleFullScreen());
  }

  // File's items for the open document are off while there's none.
  $effect(() => {
    void api.documentOpen(current !== null);
  });

  const selectedRow = $derived(current?.pages.find((p) => p.id === selected) ?? null);

  async function newSet() {
    // The last language used if its pack is still there, else the first downloaded one.
    const last = await api.lastLanguage();
    const usable = (last === "und" && downloaded.length >= 2) || downloaded.some((l) => l.tag === last);
    dialog = { kind: "newSet", name: "", language: usable ? last : (downloaded[0]?.tag ?? "") };
  }

  /** Several documents selected: instead of the open one, the main view lists them, with
   * Export of them all. A plain click on one goes back to it. */
  const chosenSets = $derived(current && extraSets.some((id) => id !== current!.id)
    ? sets.filter((s) => s.id === current!.id || extraSets.includes(s.id)) : []);
  const manySets = $derived(chosenSets.length > 1);

  /** File > Export…: the documents selected that have pages, as their context menu does. */
  function exportChosen() {
    if (!current) return;
    const chosen = sets.filter((s) => (s.id === current!.id || extraSets.includes(s.id)) && s.pages > 0);
    if (chosen.length) exportOpen = chosen.map((s) => s.id);
  }

  function setMenu(set: SetRow, x: number, y: number) {
    const among = set.id === current?.id || extraSets.includes(set.id);
    if (!among) extraSets = [];
    // Several selected: what's done to them all (their export is in the window).
    const chosen = among && extraSets.length ? sets.filter((s) => s.id === current?.id || extraSets.includes(s.id)) : [set];
    if (chosen.length > 1) {
      menu = {
        x, y,
        items: [
          { label: t("set-rename"), action: () => {}, disabled: true, hint: t("set-menu-one-document") },
          { label: t("share"), action: () => {}, disabled: true, hint: t("set-menu-one-document") },
          { label: t("set-delete-many", { count: chosen.length }), action: () => (dialog = { kind: "deleteSets", sets: chosen }), danger: true, separator: true },
        ],
      };
      return;
    }
    menu = {
      x, y,
      items: [
        { label: t("set-rename"), action: () => (dialog = { kind: "renameSet", set, name: set.name }) },
        { label: t("share"), action: () => void shareSet(set.id, set.name), hint: t("share-help") },
        { label: t("set-delete"), action: () => (dialog = { kind: "deleteSet", set }), danger: true, separator: true },
      ],
    };
  }

  /** The other pages selected besides the one shown, those with a scan: Page Area of them all
   * shows them on top of it. */
  const othersWithImages = $derived(
    current?.pages.filter((p) => extra.includes(p.id) && p.id !== selected && p.status.kind !== "imageMissing") ?? [],
  );
  /** Those drawn on top of the page shown: when very many are selected, some of them, evenly
   * spread (Page Area is still of them all). */
  const layers = $derived(spread(othersWithImages, MOST_LAYERS - 1));
  /** Their scans' resolutions, by page and image version, as they come: Page Area shows each
   * scan at the size Done gives it the area at. */
  let stackDpis = $state<Record<string, number | null>>({});
  /** The ones asked for, each once. */
  const dpisAsked = new Set<string>();
  $effect(() => {
    const set = current?.id;
    if (!set) return;
    for (const p of layers) {
      const key = `${p.id}@${p.version}`;
      if (dpisAsked.has(key)) continue;
      dpisAsked.add(key);
      api.page(set, p.id).then((d) => { stackDpis[key] = d.dpi; }, () => { dpisAsked.delete(key); });
    }
  });
  const stack = $derived(
    detail ? layers.map((p) => ({ src: pageImageUrl(detail!.set, p.id, p.version), dpi: stackDpis[`${p.id}@${p.version}`] ?? null, rect: p.rect })) : [],
  );

  /** Several pages selected: the scan view shows their scans on top of each other, and Read
   * Again, Improve with AI, Rotate and Page Area work on them all; image areas aren't shown.
   * A click in the text or a plain click on a page leaves it. */
  const multi = $derived(extra.some((id) => id !== selected));

  /** The selected pages with a scan: what Rotate, Read Again and Improve with AI work on. */
  const turnable = $derived(
    current?.pages.filter((p) => (p.id === selected || extra.includes(p.id)) && p.status.kind !== "imageMissing") ?? [],
  );

  /** Turns the selected pages with a scan, a quarter turn each. */
  function rotateSelected(clockwise: boolean) {
    if (!current || !turnable.length) return;
    const set = current.id, pages = turnable.map((p) => p.id);
    void run(() => api.rotatePages(set, pages, clockwise));
  }

  function pageMenu(page: PageRow, x: number, y: number) {
    if (!current) return;
    const set = current.id, last = current.pages.length;
    const many = extra.length > 0;
    const indices = () => current!.pages.flatMap((p, i) => (p.id === selected || extra.includes(p.id) ? [i] : []));
    const chosen = () => current!.pages.filter((p) => p.id === selected || extra.includes(p.id));
    menu = {
      x, y,
      items: [
        { label: t("page-rescan"), action: () => rescan(page), disabled: many || scanner?.status.kind !== "ready",
          hint: many ? t("page-menu-one-page") : scanner?.status.kind !== "ready" ? t("page-rescan-no-scanner") : t("page-rescan-help") },
        { label: t("page-move-first"), action: () => run(() => api.movePages(set, indices(), 0)), separator: true },
        { label: t("page-move-last"), action: () => run(() => api.movePages(set, indices(), last)) },
        { label: many ? t("page-remove-many", { count: chosen().length }) : t("page-remove"), action: () => (dialog = { kind: "removePages", pages: chosen() }),
          danger: true, separator: true },
      ],
    };
  }

  // MARK: Sharing

  /** What a file is being written or read for: nothing else is done meanwhile. */
  let working = $state<string | null>(null);

  /** Share Document…: the set as one file, for someone who goes on editing it. */
  async function shareSet(set: SetId, name: string) {
    await run(async () => {
      const path = await api.chooseShareFile(set, t("share-prompt"), t("shared-kind"));
      if (!path) return;
      working = t("share-working", { name });
      try { await api.shareSet(set, path); } finally { working = null; }
    });
  }

  /** Shared documents to import, one after another: chosen, dropped on the window or opened in
   * the file manager. */
  let toImport = $state<string[]>([]);
  /** The library is shown: what was opened at the start can be imported. */
  let ready = $state(false);

  async function chooseShared() {
    await run(async () => {
      const path = await api.chooseSharedFile(t("import-shared-prompt"), t("shared-kind"));
      if (path) toImport.push(path);
    });
  }

  function takeOpened() {
    void run(async () => { toImport.push(...(await api.openedFiles())); });
  }

  $effect(() => {
    // Each waits for the sheet or question open now; Page Area asks about its changes first.
    if (!ready || !toImport.length || covered()) return;
    // (Keep Editing drops them, or it would ask again at once).
    if (pageAreaEditing) { untrack(leaveArea); return; }
    untrack(() => void importShared(toImport.shift()!, null));
  });

  async function importShared(path: string, ifThere: "replace" | "keepBoth" | null) {
    working = t("import-shared-working");
    await run(async () => {
      try {
        const done = await api.importShared(path, ifThere, t("set-untitled"));
        if (done.kind === "there") {
          dialog = { kind: "sharedThere", path, name: done.name, here: done.changedHere, inFile: done.changedInFile };
          return;
        }
        await loadSets();
        extraSets = [];
        await openSet(done.set);
      } finally {
        working = null;
      }
    });
  }

  /** Replace or Keep Both. (`path` comes as an argument: the question's own is gone with it.) */
  function answerShared(path: string, ifThere: "replace" | "keepBoth") {
    dialog = null;
    void importShared(path, ifThere);
  }

  const dateTime = (stored: string) => new Date(stored).toLocaleString(locale(), { dateStyle: "medium", timeStyle: "short" });

  // MARK: Importing files

  /** Import Images or PDF…: the files chosen go to the end of the set. */
  async function chooseFiles() {
    if (!current || manySets) return;
    const set = current.id;
    const paths = await api.chooseImportFiles(t("import-files-prompt"), t("import-files-kind"));
    if (paths.length) await run(() => api.importFiles(set, paths, null));
  }

  /** Files dragged over the window: where in the page list they'd go (null: the end). */
  let fileDrop = $state<{ at: number | null } | null>(null);

  function dropIndex(x: number, y: number): number | null {
    const list = document.querySelector<HTMLElement>(".pages .list");
    const r = list?.getBoundingClientRect();
    if (!list || !r || x < r.left || x > r.right || y < r.top || y > r.bottom) return null;
    const items = [...list.querySelectorAll<HTMLElement>("[data-page]")];
    const i = items.findIndex((item) => { const b = item.getBoundingClientRect(); return y < b.top + b.height / 2; });
    return i < 0 ? items.length : i;
  }

  const isShared = (path: string) => path.toLowerCase().endsWith(".scanman");

  function fileDrag(e: DragDropEvent) {
    // Shared documents are documents of their own, not pages of this one.
    if (e.type === "drop" && !covered()) toImport.push(...e.paths.filter(isShared));
    if (!current || covered()) { fileDrop = null; return; }
    if (e.type === "leave") { fileDrop = null; return; }
    // The position is in the window's physical pixels.
    const at = e.type === "enter" || e.type === "over" || e.type === "drop"
      ? dropIndex(e.position.x / devicePixelRatio, e.position.y / devicePixelRatio) : null;
    if (e.type === "drop") {
      fileDrop = null;
      const set = current.id;
      const files = e.paths.filter((p) => !isShared(p));
      if (files.length) void run(() => api.importFiles(set, files, at));
    } else {
      fileDrop = { at };
    }
  }

  function scan() {
    if (manySets) return;
    if (current && scanner?.status.kind === "ready") void run(() => api.scan(current!.id, null));
  }

  /** Read Again: the recognized text replaces the page's own, after asking if it was typed. */
  /** Read Again: of `pages`, asking first when text was typed on any of them. */
  function readAgain(pages: PageRow[]) {
    if (!current || !pages.length) return;
    const typed = pages.filter((p) => p.typed);
    if (typed.length) dialog = { kind: "readAgain", pages, typed };
    else void readPages(pages);
  }
  function readPages(pages: PageRow[]) {
    const set = current!.id;
    return run(async () => { for (const p of pages) await api.readPage(set, p.id); });
  }

  function rescan(page: PageRow) {
    if (!current) return;
    if (page.typed) dialog = { kind: "rescan", page };
    else void run(() => api.scan(current!.id, page.id));
  }

  async function confirmDialog() {
    const d = dialog;
    if (!d) return;
    dialog = null;
    await run(async () => {
      switch (d.kind) {
        case "newSet": {
          const id = await api.createSet(d.name.trim(), d.language, t("set-untitled"));
          await loadSets();
          await openSet(id);
          break;
        }
        case "renameSet": {
          const id = await api.renameSet(d.set.id, d.name.trim());
          const page = shownPages.get(d.set.id);
          if (page) shownPages.set(id, page);
          await loadSets();
          if (current?.id === d.set.id) await openSet(id);
          break;
        }
        case "deleteSet": {
          const was = sets.findIndex((s) => s.id === d.set.id);
          await api.deleteSet(d.set.id);
          await loadSets();
          if (current?.id === d.set.id) await openSet(sets[Math.min(was, sets.length - 1)]?.id ?? null);
          break;
        }
        case "deleteSets": {
          const ids = d.sets.map((s) => s.id);
          const was = sets.findIndex((s) => s.id === current?.id);
          extraSets = [];
          try {
            for (const id of ids) await api.deleteSet(id);
          } finally {
            await loadSets();
            if (current && ids.includes(current.id)) await openSet(sets[Math.min(was, sets.length - 1)]?.id ?? null);
          }
          break;
        }
        case "removePages":
          if (current) await api.removePages(current.id, d.pages.map((p) => p.id));
          break;
        case "rescan":
          if (current) await api.scan(current.id, d.page.id);
          break;
        case "readAgain":
          if (current) for (const p of d.pages) await api.readPage(current.id, p.id);
          break;
        case "improve":
          if (current) await api.improveWithAi(current.id, d.pages.map((p) => p.id));
          break;
      }
    });
  }

  /** Improve with AI: Claude's text takes the page text's place when it arrives (one step to
   *  undo); text typed on the page is asked about first, as Read Again does. */
  /** Improve with AI: `pages` each read by Claude, asking first when text was typed on any. */
  function improve(pages: PageRow[]) {
    if (!current || !pages.length) return;
    const typed = pages.filter((p) => p.typed);
    if (typed.length) { dialog = { kind: "improve", pages, typed }; return; }
    const set = current.id;
    void run(() => api.improveWithAi(set, pages.map((p) => p.id)));
  }

  /** The words marked [?] in each page's text, as the document has them. */
  const gapCounts = $derived(doc ? pageSections(docText, doc.view.pages.length).map(gaps.count) : []);
  const gapTotal = $derived(gapCounts.reduce((a, b) => a + b, 0));

  /** Fill Gaps: the page shown if it has gaps, else the first page that has. */
  async function fillGaps() {
    if (!doc || !current) return;
    const set = current.id;
    const at = gapCounts[doc.view.pages.indexOf(selected ?? "")] ? doc.view.pages.indexOf(selected!) : gapCounts.findIndex((n) => n > 0);
    const id = doc.view.pages[at];
    if (!id) return;
    await api.flushDrafts();
    const page = await api.page(set, id);
    if (id !== selected) { followed = null; selected = id; extra = []; }
    filling = { page, text: pageSections(docText, doc.view.pages.length)[at] };
  }

  async function filled(text: string) {
    const f = filling;
    filling = null;
    if (!f) return;
    await run(() => api.fillPageGaps(f.page.set, f.page.id, text));
  }

  function key(e: KeyboardEvent) {
    focusChanged++;
    const target = e.target instanceof Element ? e.target : null;
    const redoY = !e.shiftKey && e.key.toLowerCase() === "y" && !onMac;
    if (modHeld(e) && (e.key.toLowerCase() === "z" || redoY) && !e.defaultPrevented && !isField(target) && !editorOf(target) && !covered()) {
      // Outside the texts: the application's last change (Ctrl+Y redoes on Windows and Linux).
      e.preventDefault();
      keyAppUndo(e.shiftKey || redoY);
      return;
    }
    const item = e.defaultPrevented ? null : menuKey(e);
    if (item) {
      e.preventDefault();
      menuAction(item, true);
      return;
    }
    if (dialog || menu || settingsOpen || aboutOpen || updating || manager || filling) return;
    const inList = (e.target as HTMLElement | null)?.closest?.(".pages");
    if (inList && (e.key === "Backspace" || e.key === "Delete") && selectedRow) {
      e.preventDefault();
      dialog = { kind: "removePages", pages: current!.pages.filter((p) => p.id === selected || extra.includes(p.id)) };
    }
  }

  /** The downloaded language packs, by name: what sets can be read in. */
  const downloaded = $derived(
    languages.filter((l) => l.tag !== "und" && l.downloaded).sort((a, b) => languageName(a.tag).localeCompare(languageName(b.tag), locale())),
  );
  const detectHint = $derived(
    downloaded.length >= 2
      ? t("language-detect-among", { languages: downloaded.map((l) => languageName(l.tag)).join(", ") })
      : t("language-detect-none"),
  );
  const download = (model: string) => run(() => api.downloadModel(model));

  $effect(() => {
    // A new set's language, once the first pack is downloaded.
    if (dialog?.kind === "newSet" && dialog.language === "" && downloaded.length) dialog.language = downloaded[0].tag;
  });

  /** The language manager, and the languages ticked when it opens. */
  let manager = $state<{ preselect?: string[] } | null>(null);

  /** The set's language, when its pack isn't downloaded (removed, or the set came from elsewhere). */
  const missingPack = $derived.by(() => {
    const tag = current?.language;
    if (!tag || tag === "und") return null;
    const l = languages.find((x) => x.tag === tag);
    if (!l || l.downloaded) return null;
    return reading?.waiting.some((w) => w.model === l.model && w.downloading !== null) ? null : l;
  });

</script>

<!-- `minor`: shown as its icon a step before the rest, when the bar is short of room. -->
{#snippet label(icon: string, text: string, minor = false)}<span class="ic" class:minor>{#if isIconName(icon)}<Icon name={icon} />{:else}{icon}{/if}</span><span class="label" class:minor>{text}</span>{/snippet}

{#snippet addAreaButton(drawable: boolean, drawing: boolean, view: () => ScanView | undefined)}
  <button class="icon-button" class:on={drawing} aria-pressed={drawing} disabled={pageAreaEditing || (!drawable && !drawing)} title={tip(t("image-area-add"), undefined, t("image-area-add-help"))} aria-label={t("image-area-add")}
    onclick={() => view()?.toggleDrawing()}><Icon name="addArea" /></button>
{/snippet}

<!-- Read Again and Improve with AI, or Claude's progress and Cancel in their place. -->
{#snippet readingButtons(detail: PageDetail, row: PageRow)}
  {#if detail.improving !== null || detail.aiWaiting}
    <span class="ai-progress"><span class="ai-spark"><Icon name="scanTextAi" /></span>
      {detail.improving === null ? t("ai-waiting") : detail.improving ? t("ai-improving", { chars: detail.improving }) : t("ai-improving-start")}</span>
    <button title={tip(t("ai-cancel"), undefined, t("ai-cancel-help"))} onclick={() => run(() => api.cancelAi(detail.set, detail.id))}>{t("ai-cancel")}</button>
  {:else}
    <div class="group" role="group" aria-label={t("text-reading")}>
      <button class="icon-button" title={tip(t("page-read-again"), undefined, t(multi ? "page-read-again-many-help" : "page-read-again-help"))} aria-label={t("page-read-again")}
        disabled={pageAreaEditing || detail.status.kind === "imageMissing" || detail.status.kind === "reading"}
        onclick={() => readAgain(multi ? turnable : [row])}><Icon name="scanText" /></button>
      <button class="ai icon-button" title={tip(t("ai-improve"), undefined, t(multi ? "ai-improve-many-help" : "ai-improve-help"))} aria-label={t("ai-improve")} disabled={pageAreaEditing || detail.status.kind === "imageMissing"}
        onclick={() => improve(multi ? turnable : [row])}><Icon name="scanTextAi" /></button>
    </div>
  {/if}
{/snippet}

{#snippet findButton(editor: () => TextEditor | undefined)}
  <button class="icon-button" title={tip(t("find-and-replace"), shortcut("Mod+F"), t("find-help", { next: shortcut("Mod+G"), previous: shortcut("Mod+Shift+G") }))} aria-label={t("find-and-replace")} onclick={() => editor()?.find()}>
    <svg width="16" height="16" viewBox="0 0 16 16" aria-hidden="true">
      <circle cx="6.5" cy="6.5" r="4.6" fill="none" stroke="currentColor" stroke-width="1.6" />
      <path d="M10 10l4.4 4.4" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" />
    </svg>
  </button>
{/snippet}

<svelte:window onpointerup={textPointerUp} onpointercancel={() => (textPointer = null)} onkeydown={key} onfocusin={() => focusChanged++} onfocusout={() => focusChanged++} onkeyup={() => focusChanged++} />

<div class="window">
  <Sidebar {sets} selected={current?.id ?? null} bind:extra={extraSets} {reading} {importing}
    {update} onupdate={() => (updating = { found: update })} onupdateclose={() => (update = null)}
    onselect={(id) => run(() => openSet(id))} onnew={newSet} onmenu={setMenu}
    ondownload={download} />

  {#if manySets}
    {@const exportable = chosenSets.filter((s) => s.pages > 0)}
    {@const left = chosenSets.length - exportable.length}
    <main>
      <header class="toolbar" use:packed>
        <h2>{t("sets-selected", { count: chosenSets.length })}</h2>
        <div class="spacer"></div>
        <button class="primary packs" aria-label={t("export")} disabled={!exportable.length}
          title={tip(t("export"), undefined, !exportable.length ? t("set-export-many-none") : left ? t("set-export-left-out", { count: left }) : t("set-export-many-help"))}
          onclick={exportChosen}>{@render label("export", t("export"))}</button>
      </header>
      {#each errors as error (error.id)}
        <div class="error" role="alert" title={t("error-details", { detail: error.detail })}>
          <span>{errorText(error)}</span>
          <button class="icon-button" aria-label={t("close")} onclick={() => (errors = errors.filter((x) => x.id !== error.id))}><Icon name="x" /></button>
        </div>
      {/each}
      <ul class="chosen-sets">
        {#each chosenSets as s (s.id)}
          <li><span>{s.name}</span> <span class="muted">{t("set-pages", { count: s.pages })}</span></li>
        {/each}
      </ul>
    </main>
  {:else if current}
    <section class="pages" class:file-drop={fileDrop !== null}>
      <!-- A toolbar of icons, for the narrow panel: what adds pages (scanning's progress while it
           scans), then the selected pages' breaks. The page count under it. -->
      <div class="pages-header">
        <AddPage {scanner} onscan={scan} oncancel={() => run(api.cancelScan)}
          onsettings={(dpi, color, id) => run(() => api.setScanSettings(dpi, color, id))} onimport={chooseFiles} />
      </div>
      <div class="muted count" title={t("drag-help")}>{t("set-pages", { count: current.pages.length })}</div>
      {#if current.pages.length}
        <PageList set={current.id} pages={current.pages} bind:selected bind:extra fileDropAt={fileDrop?.at ?? null}
          onmove={(from, to) => run(() => api.movePages(current!.id, from, to))} onmenu={pageMenu} />
      {:else}
        <div class="placeholder small">
          <p><strong>{t("no-pages")}</strong></p>
          <p class="first-page"><AddPage {scanner} label={t("add-page")} onscan={scan} oncancel={() => run(api.cancelScan)}
            onsettings={(dpi, color, id) => run(() => api.setScanSettings(dpi, color, id))} onimport={chooseFiles} /></p>
          <p class="muted">{t("no-pages-help")}</p>
        </div>
      {/if}
    </section>

    <main>
      <header class="toolbar" use:packed>
        <h2 title={current.name}>{current.name}</h2>
        <label class="language" title={t("text-language-help")}>
          <span class="muted">{t("text-language")}</span>
          <LanguagePicker {languages} value={current.language} onmanage={() => (manager = {})}
            onchange={(tag) => run(() => api.setLanguage(current!.id, tag))} />
        </label>
        {#if missingPack}
          <span class="hint-inline warn">{t("language-pack-missing", { language: languageName(missingPack.tag) })}</span>
          <button onclick={() => download(missingPack!.model!)}>{t("reading-download", { size: megabytes(missingPack.size) })}</button>
        {:else if current.language === "und"}
          <span class="hint-inline" class:warn={downloaded.length < 2} title={detectHint}>{detectHint}</span>
        {/if}
        <div class="spacer"></div>
        <!-- What's done with the whole document, at the set's own bar: its details, and export. -->
        <button class="icon-button" title={tip(t("details"), undefined, t("details-help"))} aria-label={t("details")} onclick={() => (showDetails = true)}><Icon name="info" /></button>
        <button class="primary packs" title={tip(t("export"), undefined, t("export-help"))} aria-label={t("export")} disabled={!current.pages.length}
          onclick={() => (exportOpen = [current!.id])}>{@render label("export", t("export"))}</button>
      </header>

      {#each errors as error (error.id)}
        <div class="error" role="alert" title={t("error-details", { detail: error.detail })}>
          <span>{errorText(error)}</span>
          <button class="icon-button" aria-label={t("close")} onclick={() => (errors = errors.filter((x) => x.id !== error.id))}><Icon name="x" /></button>
        </div>
      {/each}

      {#if current.ai && (current.ai.total > 1 || current.ai.failed.length)}
        <AiRun run={current.ai} onstop={() => run(() => api.stopAiRun(current!.id))} onclose={() => run(() => api.closeAiRun(current!.id))}
          onpage={(id) => { selected = id; extra = []; }}
          onretry={(ids) => improve(current!.pages.filter((p) => ids.includes(p.id) && p.status.kind !== "imageMissing"))} />
      {/if}

      {#if detail && selectedRow}
        <div class="page" class:splitting bind:this={pageView}
          style:grid-template-columns="minmax(0, {split}fr) minmax(0, {1 - split}fr)">
          <section class="scan-pane">
            <div class="page-bar" use:packed>
              <StatusIcon status={detail.status} />
              {#if multi}
                <strong>{t("page-area-together", { count: extra.filter((id) => id !== selected).length + 1 })}</strong>
              {:else}
                <strong>{t("page-number", { number: detail.number })}</strong>
                {#if detail.status.kind !== "ok"}<span class="muted status">{statusText(detail.status)}</span>{/if}
              {/if}
              <div class="spacer"></div>
              {#if !multi}
                {@render addAreaButton(pageDrawable, pageDrawing, () => pageScan)}
                <span class="sep"></span>
              {/if}
              {@render readingButtons(detail, selectedRow)}
              <span class="sep"></span>
              <button class="icon-button" class:check={detail.fit === "text"} aria-pressed={pageAreaEditing} aria-label={t("page-area")}
                title={tip(t("page-area"), undefined, pageAreaEditing ? t("page-area-done-help") : multi ? t("page-area-menu-help-many") : fitText(detail.fit))}
                disabled={detail.status.kind === "imageMissing"} onclick={() => pageScan?.toggleArea()}><Icon name="crop" /></button>
              <span class="sep"></span>
              <div class="group" role="group" aria-label={t("page-rotate")}>
                <button class="icon-button" title={tip(t("page-rotate-left"), undefined, turnable.length > 1 ? t("page-rotate-many-help") : undefined)} aria-label={t("page-rotate-left")}
                  disabled={pageAreaEditing || detail.status.kind === "imageMissing"} onclick={() => rotateSelected(false)}><Icon name="rotateLeft" /></button>
                <button class="icon-button" title={tip(t("page-rotate-right"), undefined, turnable.length > 1 ? t("page-rotate-many-help") : undefined)} aria-label={t("page-rotate-right")}
                  disabled={pageAreaEditing || detail.status.kind === "imageMissing"} onclick={() => rotateSelected(true)}><Icon name="rotateRight" /></button>
              </div>
            </div>
            <div class="scan-area">
              {#if detail.status.kind === "imageMissing"}
                <div class="placeholder"><p class="muted">{t("image-missing-detail")}</p></div>
              {:else}
                <ScanView bind:this={pageScan} bind:areaEditing={pageAreaEditing} bind:drawing={pageDrawing} bind:drawable={pageDrawable} src={pageImageUrl(detail.set, detail.id, detail.version)} alt={t("page-image-alt", { number: detail.number })}
                  edges={detail.edges} rect={detail.rect} dpi={detail.dpi} fit={detail.fit} detected={detail.detected}
                  onareaexit={leaveArea}
                  {stack} stackCount={othersWithImages.length}
                  onrectall={(rect) => run(() => api.setPageRects(detail!.set, [detail!.id, ...othersWithImages.map((p) => p.id)], rect, detail!.id))}
                  onresetall={() => run(() => api.resetPageRects(detail!.set, [detail!.id, ...othersWithImages.map((p) => p.id)]))}
                  areas={multi ? null : detail.areas} {selectedArea} onareaselect={(id) => (selectedArea = id)} onareadraw={areaDrawn}
                  onareachange={(id, quad) => run(() => api.updateFigure(detail!.set, detail!.id, id, quad))}
                  onarearemove={(id) => { selectedArea = null; void run(() => api.removeFigure(detail!.set, detail!.id, id)); }}
                  onareafit={(id) => api.fitFigure(detail!.set, detail!.id, id).catch((e) => { report(e); return true; })}
                  onrect={(rect) => run(() => api.setPageRect(detail!.set, detail!.id, rect))}
                  onreset={() => run(() => api.resetPageRect(detail!.set, detail!.id))} />
              {/if}
            </div>
            {#if !multi}<IssueList page={detail} ondismiss={(i, d) => run(() => api.setIssueDismissed(detail!.set, detail!.id, i, d))}
              onimprove={() => improve(selectedRow ? [selectedRow] : [])} />{/if}
          </section>
          <section class="text-pane">
            <!-- The whole document's text, a "— Page N —" marker before each page with the
                 break's toggle. -->
            <div class="page-bar" use:packed>
              <strong>{t("document-title")}</strong>
              <div class="spacer"></div>
              {#if !showPreview || gapTotal > 0}
                <div class="group" role="group" aria-label={t("text-correcting")}>
                  {#if !showPreview}{@render findButton(shownEditor)}{/if}
                  {#if gapTotal > 0}
                    <button title={tip(t("gaps-fill", { count: gapTotal }), undefined, t("gaps-fill-help"))} aria-label={t("gaps-fill", { count: gapTotal })}
                      onclick={() => run(fillGaps)}>{@render label(`[…] ${gapTotal}`, t("gaps-fill", { count: gapTotal }))}</button>
                  {/if}
                </div>
              {/if}
              <button class="icon-button" aria-pressed={showPreview} title={tip(t("preview"), undefined, t("preview-help"))} aria-label={t("preview")} onclick={togglePreview}><Icon name="preview" /></button>
            </div>
            <div class="text-area">
              {#if doc && doc.set === current.id && showPreview}
                <Preview bind:this={preview} set={doc.set} figures={doc.view.figures} startPage={previewStart}
                  onpage={cursorPage} onfigure={(id) => tagAtCursor(id)} />
              {/if}
              {#if doc && doc.set === current.id}
                <div class="editor-holder" class:hidden={showPreview} onwheelcapture={textScrolled} onkeydowncapture={textKey}
                  ontouchmovecapture={textScrolled} onpointerdowncapture={textPointerDown}>
                <TextEditor bind:this={documentEditor} pageKey={`document/${doc.set}`} text={doc.view.text} empty={t("document-empty")} live
                  figures={doc.view.figures.map((f) => f.id)} breaks={doc.view.breaks} {breakToggle}
                  markers={(number) => t("document-page-marker", { number })} markerHelp={t("document-markers-help")} oncursor={textCursorPage} ontag={textTag}
                  revision={docRevision} spelling={speller(doc.set, null)}
                  onscroll={() => { if (!showPreview) syncScan(); }}
                  onchange={typed} />
                </div>
              {/if}
            </div>
          </section>
          <div class="divider" style:left="{split * 100}%" role="separator" aria-orientation="vertical"
            aria-valuenow={Math.round(split * 100)} title={t("split-help")}
            onpointerdown={splitDown} onpointermove={splitMove} onpointerup={splitUp} onpointercancel={splitUp}
            ondblclick={resetSplit}></div>
        </div>
      {:else if current.pages.length}
        <div class="placeholder">
          <p><strong>{t("no-page-selected")}</strong></p>
          <p class="muted">{t("no-page-selected-help")}</p>
        </div>
      {:else}
        <div class="placeholder">
          <p><strong>{t("no-pages")}</strong></p>
          <p class="muted">{t("no-pages-help")}</p>
        </div>
      {/if}
    </main>
  {:else}
    <main>
      {#each errors as error (error.id)}
        <div class="error" role="alert" title={t("error-details", { detail: error.detail })}>
          <span>{errorText(error)}</span>
          <button class="icon-button" aria-label={t("close")} onclick={() => (errors = errors.filter((x) => x.id !== error.id))}><Icon name="x" /></button>
        </div>
      {/each}
      <div class="placeholder">
        <p><strong>{t("no-set-selected")}</strong></p>
        <p class="muted">{t("no-set-selected-help")}</p>
        <button class="primary" onclick={newSet}>{t("set-new")}</button>
      </div>
    </main>
  {/if}
</div>

{#if menu}
  <Menu x={menu.x} y={menu.y} items={menu.items} onclose={() => (menu = null)} />
{/if}

{#if manager}
  <ManageLanguages {languages} {reading} preselect={manager.preselect}
    ondownload={(models) => models.forEach(download)} onremove={(model) => run(() => api.removeModel(model))}
    oncancel={(model) => run(() => api.cancelDownload(model))}
    onclose={() => (manager = null)} />
{/if}

{#if filling}
  <GapFiller page={filling.page} text={filling.text} ondone={filled} oncancel={() => (filling = null)} />
{/if}

{#if aboutOpen}
  <About onclose={() => (aboutOpen = false)} />
{/if}

{#if updating}
  <UpdateSheet found={updating.found} importing={importing !== null} onclose={() => (updating = null)} />
{/if}

{#if settingsOpen}
  <Settings onclose={() => (settingsOpen = false)}
    onmanage={() => { settingsOpen = false; manager = {}; }} />
{/if}

{#if dialog?.kind === "newSet"}
  <Dialog title={t("set-new-title")} confirm={t("create")} canConfirm={dialog.language !== ""}
    onconfirm={confirmDialog} oncancel={() => (dialog = null)}>
    <label class="field"><span>{t("set-name")}</span>
      <input type="text" placeholder={t("set-untitled")} bind:value={dialog.name} /></label>
    <label class="field"><span>{t("text-language")}</span>
      {#if downloaded.length}
        <LanguagePicker {languages} value={dialog.language} onmanage={() => (manager = {})}
          onchange={(tag) => dialog?.kind === "newSet" && (dialog.language = tag)} />
      {:else}
        <button onclick={() => (manager = {})}>{t("manage-languages")}</button>
      {/if}</label>
    <p class="muted hint">
      {!downloaded.length ? t("language-none") : dialog.language === "und" ? detectHint : t("text-language-help")}
    </p>
  </Dialog>
{:else if dialog?.kind === "renameSet"}
  <Dialog title={t("set-rename-title")} confirm={t("rename")} canConfirm={dialog.name.trim().length > 0}
    onconfirm={confirmDialog} oncancel={() => (dialog = null)}>
    <label class="field"><span>{t("set-name")}</span><input type="text" bind:value={dialog.name} /></label>
  </Dialog>
{:else if dialog?.kind === "deleteSet"}
  <Dialog title={t("set-delete-title", { name: dialog.set.name })} detail={t("set-delete-detail")} confirm={t("delete")}
    confirmKind="danger" onconfirm={confirmDialog} oncancel={() => (dialog = null)} />
{:else if dialog?.kind === "deleteSets"}
  <Dialog title={t("set-delete-many-title", { count: dialog.sets.length })} detail={t("set-delete-many-detail")} confirm={t("delete")}
    confirmKind="danger" onconfirm={confirmDialog} oncancel={() => (dialog = null)} />
{:else if dialog?.kind === "areaUnsaved"}
  <Dialog title={t("page-area-unsaved-title")} detail={t("page-area-unsaved-detail")} confirm={t("page-area-save")}
    cancel={t("page-area-keep-editing")} other={t("page-area-discard")}
    onconfirm={() => { dialog = null; pageScan?.finishEditing(); }}
    onother={() => { dialog = null; pageScan?.cancelEditing(); }}
    oncancel={() => { dialog = null; toImport = []; }} />
{:else if dialog?.kind === "sharedThere"}
  {@const { path, name, here, inFile } = dialog}
  <Dialog title={t("shared-there-title", { name })} detail={t("shared-there-detail")} confirm={t("replace")} other={t("keep-both")}
    onconfirm={() => answerShared(path, "replace")}
    onother={() => answerShared(path, "keepBoth")}
    oncancel={() => (dialog = null)}>
    {#if here && inFile}
      <p class="changed">{t("shared-there-here", { date: dateTime(here) })}<br />{t("shared-there-file", { date: dateTime(inFile) })}</p>
    {/if}
  </Dialog>
{:else if dialog?.kind === "removePages"}
  {@const one = dialog.pages.length === 1}
  <Dialog title={one ? t("page-remove-title", { number: dialog.pages[0].number }) : t("page-remove-many-title", { count: dialog.pages.length })}
    detail={t(one ? "page-remove-detail" : "page-remove-many-detail")} confirm={t("remove")}
    confirmKind="danger" onconfirm={confirmDialog} oncancel={() => (dialog = null)} />
{:else if dialog?.kind === "improve" || dialog?.kind === "readAgain"}
  {@const one = dialog.typed.length === 1}
  {@const kind = dialog.kind === "improve" ? "ai-improve" : "page-read-again"}
  <Dialog title={one ? t(`${kind}-title`, { number: dialog.typed[0].number }) : t(`${kind}-many-title`, { pages: dialog.typed.map((p) => p.number).join(", ") })}
    detail={t(one ? `${kind}-detail` : `${kind}-many-detail`)} confirm={t("replace")}
    onconfirm={confirmDialog} oncancel={() => (dialog = null)} />
{:else if dialog?.kind === "rescan"}
  <Dialog title={t("page-rescan-title", { number: dialog.page.number })} detail={t("page-rescan-detail")} confirm={t("rescan")}
    onconfirm={confirmDialog} oncancel={() => (dialog = null)} />
{/if}

{#if exportOpen}
  <ExportDialog sets={exportOpen} onclose={() => (exportOpen = null)} />
{/if}

{#if working}
  <Working text={working} />
{/if}

{#if showDetails && current}
  <DetailsSheet set={current.id} onclose={() => (showDetails = false)} />
{/if}

<style>
  .window { display: grid; grid-template-columns: 230px 180px 1fr; height: 100%; }
  .window:has(> main:nth-child(2)) { grid-template-columns: 230px 1fr; }
  .pages { display: flex; flex-direction: column; min-height: 0; border-right: 1px solid var(--line); background: var(--panel); }
  /* As tall as the set's toolbar beside it. */
  .pages-header { padding: 8px 10px; display: flex; align-items: center; gap: 4px; min-height: 34px; border-bottom: 1px solid var(--line); }
  .pages > .count { padding: 8px 14px 0; font-size: 12px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .pages.file-drop { box-shadow: inset 0 0 0 2px var(--accent); }
  .pages :global(.list) { flex: 1; min-height: 0; }
  main { display: flex; flex-direction: column; min-width: 0; min-height: 0; }
  .chosen-sets { list-style: none; margin: 0; padding: 16px 20px; overflow-y: auto; display: grid; gap: 8px; align-content: start; font-size: 15px; }
  .chosen-sets li { overflow-wrap: anywhere; }
  .toolbar { display: flex; align-items: center; gap: 12px; padding: 8px 12px; border-bottom: 1px solid var(--line); min-height: 34px; }
  .toolbar h2 { margin: 0; font-size: 15px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; min-width: 60px; }
  .language { display: flex; align-items: center; gap: 6px; white-space: nowrap; }
  .hint-inline { color: var(--muted); font-size: 12px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; min-width: 0; max-width: 300px; }
  .hint-inline.warn { color: var(--warning); }
  .spacer { flex: 1; }
  .error { display: flex; align-items: center; gap: 8px; margin: 8px 12px 0; padding: 6px 6px 6px 12px; border-radius: 7px; background: var(--error-bg); color: var(--error-fg); border: 1px solid var(--error-line); }
  .error span { flex: 1; }
  .page { flex: 1; display: grid; min-height: 0; position: relative; }
  .page.splitting { cursor: col-resize; user-select: none; }
  .divider { position: absolute; top: 0; bottom: 0; width: 9px; transform: translateX(-50%); cursor: col-resize; z-index: 5; }
  .divider:hover, .page.splitting .divider { background: linear-gradient(to right, transparent 3px, var(--accent-soft) 3px, var(--accent-soft) 6px, transparent 6px); }
  .scan-pane, .text-pane { display: flex; flex-direction: column; min-width: 0; min-height: 0; }
  .scan-pane { border-right: 1px solid var(--line); }
  .page-bar { display: flex; align-items: center; gap: 8px; padding: 6px 10px; border-bottom: 1px solid var(--line); min-height: 28px; }
  .page-bar .status { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; min-width: 0; }
  .page-bar strong, .page-bar button, .page-bar .group { white-space: nowrap; flex-shrink: 0; }
  /* A bar whose contents don't fit (packed.ts): buttons keep their icons (their names in the
     tooltips), and what's only said goes. */
  .ic { display: none; }
  /* The bars' buttons alike: one height, their icons centred, names and icons spaced the same. */
  .page-bar button:not(.icon-button) { display: inline-flex; align-items: center; justify-content: center; gap: 4px; box-sizing: border-box; height: 26px; padding: 0 8px; }
  .page-bar button :global(svg) { display: block; flex: none; }
  .page-bar:global(.compact) .ic, .page-bar:global(.brief) .ic.minor { display: inline; }
  .page-bar:global(.brief) .label.minor { display: none; }
  .page-bar .sep { width: 1px; height: 18px; background: var(--line); flex: none; }
  .page-bar:global(.compact) .label { display: none; }
  /* Down to their icons, as big as the icon buttons. */
  .page-bar button.icon-button.check:not([aria-pressed="true"]) { color: var(--warning); }
  .toolbar:global(.compact) button.packs { box-sizing: border-box; width: 26px; height: 26px; padding: 0;
    display: inline-flex; align-items: center; justify-content: center; }
  .toolbar:global(.compact) button.packs :global(svg) { display: block; width: 16px; height: 16px; }
  .toolbar:global(.tight) .language > .muted, .toolbar:global(.tight) .hint-inline:not(.warn) { display: none; }
  .toolbar:global(.compact) .label, .toolbar:global(.compact) :global(.status .line) { display: none; }
  .toolbar:global(.compact) .ic { display: inline; }
  .scan-area { flex: 1; position: relative; min-height: 120px; }
  .scan-pane :global(.issues) { border-top: 1px solid var(--line); flex: none; }
  .text-area { flex: 1; position: relative; min-height: 0; }
  .ai-progress { color: var(--ai-text); font-size: 12px; white-space: nowrap; font-variant-numeric: tabular-nums; }
  .ai-spark { color: var(--ai-text); }
  .ai-progress .ai-spark { display: inline-block; animation: pulse 1.2s ease-in-out infinite; }
  @keyframes pulse { from, to { opacity: 1; } 50% { opacity: 0.3; } }
  /* Buttons that belong together, joined. */
  .group { display: inline-flex; }
  .group > :global(button) { border-radius: 0; margin-left: -1px; }
  .group > :global(button:first-child) { border-radius: 6px 0 0 6px; margin-left: 0; }
  .group > :global(button:last-child) { border-radius: 0 6px 6px 0; }
  .group > :global(button:only-child) { border-radius: 6px; }
  .group > :global(button.ai) { position: relative; }
  .placeholder { flex: 1; display: flex; flex-direction: column; align-items: center; justify-content: center; text-align: center; padding: 30px; line-height: 1.4; }
  .placeholder p { margin: 0 0 6px; max-width: 380px; }
  .placeholder.small { padding: 20px 12px; }
  .placeholder .first-page { margin: 10px 0 12px; display: flex; gap: 4px; justify-content: center; max-width: 100%; }
  .field { display: grid; gap: 4px; }
  .field span { font-weight: 600; }
  .hint { margin: 0; font-size: 12px; line-height: 1.35; }
  .changed { margin: 0; line-height: 1.5; }
  .editor-holder { position: absolute; inset: 0; }
  .editor-holder.hidden { display: none; }
  button.on { background: var(--accent-soft); border-color: var(--accent); }
</style>
