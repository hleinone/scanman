<script lang="ts">
  // The window: sets on the left, the chosen set's pages next to them, and the chosen page's
  // scan, check and text. All state lives in the application; this asks for its view models
  // again whenever an event says something changed.
  import { onMount, tick } from "svelte";
  import { listen } from "@tauri-apps/api/event";
  import { getCurrentWebview, type DragDropEvent } from "@tauri-apps/api/webview";
  import {
    api, isAppError, onEvent, pageImageUrl,
    type AppError, type AppEvent, type DocumentAction, type DocumentView, type LanguageChoice, type PageDetail,
    type PageRow, type Quad, type AreaAction, type ReadingView, type ScanPlace, type ScannerView, type SetId, type SetRow, type SetStage, type SetView,
  } from "./lib/api";
  import { errorMessage, languageName, locale, megabytes, t } from "./lib/i18n";
  import { statusText } from "./lib/issues";
  import { holdPointer, releasePointer } from "./lib/dragging";
  import Dialog from "./lib/Dialog.svelte";
  import IssueList from "./lib/IssueList.svelte";
  import LanguagePicker from "./lib/LanguagePicker.svelte";
  import ManageLanguages from "./lib/ManageLanguages.svelte";
  import Settings from "./lib/Settings.svelte";
  import About from "./lib/About.svelte";
  import Menu, { type MenuItem } from "./lib/Menu.svelte";
  import type { Speller } from "./lib/spelling";
  import PageList from "./lib/PageList.svelte";
  import ScanButton from "./lib/ScanButton.svelte";
  import ScanView from "./lib/ScanView.svelte";
  import Sidebar from "./lib/Sidebar.svelte";
  import StatusIcon from "./lib/StatusIcon.svelte";
  import TextEditor from "./lib/TextEditor.svelte";
  import GapFiller from "./lib/GapFiller.svelte";
  import Preview from "./lib/Preview.svelte";
  import DetailsSheet from "./lib/DetailsSheet.svelte";
  import ExportDialog from "./lib/ExportDialog.svelte";
  import { follow, readingLine } from "./lib/scrollSync";
  import * as gaps from "./lib/gaps";
  import { markerLineOf } from "./lib/markers";
  import { packed } from "./lib/packed";
  import { editorOf, isField, keyAppUndo, menuUndo, setAppHistory, undoTarget } from "./lib/undoing";
  import { openSearchPanel } from "@codemirror/search";

  let sets = $state<SetRow[]>([]);
  let languages = $state<LanguageChoice[]>([]);
  let current = $state<SetView | null>(null);
  let selected = $state<string | null>(null);
  let extra = $state<string[]>([]);
  let detail = $state<PageDetail | null>(null);
  let scanner = $state<ScannerView | null>(null);
  let reading = $state<ReadingView | null>(null);
  let errors = $state<(AppError & { id: number })[]>([]);
  let menu = $state<{ x: number; y: number; items: MenuItem[] } | null>(null);

  type DialogState =
    | { kind: "newSet"; name: string; language: string }
    | { kind: "renameSet"; set: SetRow; name: string }
    | { kind: "deleteSet"; set: SetRow }
    | { kind: "removePage"; page: PageRow }
    | { kind: "rescan"; page: PageRow }
    | { kind: "readAgain"; page: PageRow }
    | { kind: "intoDocument"; what: "readAgain" | "rescan" | "ai"; page: PageRow }
    | { kind: "useAi"; page: PageDetail; fill: boolean }
    | { kind: "improveAll"; again: boolean }
    | { kind: "combine" }
    | { kind: "combineAgain" };
  let dialog = $state<DialogState | null>(null);
  let settingsOpen = $state(false);
  let aboutOpen = $state(false);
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

  /** Fill Gaps: the page and the text being filled (`section`: its section of the document). */
  let filling = $state<{ page: PageDetail; text: string; section?: boolean } | null>(null);
  /** Claude's text shown next to the page's. */
  let compare = $state(false);
  /** The page Claude was last seen reading: its text is shown for comparing once ready. */
  let improvingPage: string | null = null;

  /** The page shown in each set, to come back to it. */
  const shownPages = new Map<SetId, string>();

  // MARK: Finishing

  /** The combined document of the set shown in Finishing. */
  let doc = $state<{ set: SetId; view: DocumentView } | null>(null);
  /** Goes up when the document was changed as a whole: the editor shows it even if focused. */
  let docRevision = $state(0);
  /** The document text as last typed (the editor's), to find page markers in. */
  let docText = $state("");
  /** Brings a line to the top of the document editor. */
  let docJump = $state<{ line: number; n: number } | null>(null);
  let jumps = 0;
  /** The page the editor's cursor is in, shown in the scan pane: the list's selection
   * follows it, and choosing a page in the list goes to its place in the text. */
  let followed: string | null = null;
  /** A page to go to once the document is there (Edit in Document). */
  let pendingJump: string | null = null;
  let documentEditor = $state<TextEditor>();
  let preview = $state<Preview>();
  /** The document shown rendered (the text stays open underneath), and from which line. */
  let showPreview = $state(false);
  let previewStart = $state(0);

  async function togglePreview() {
    if (!showPreview) {
      previewStart = documentEditor?.topLine() ?? 0;
      showPreview = true;
    } else {
      const line = preview?.topLine() ?? 0;
      showPreview = false;
      await tick();
      documentEditor?.scrollToLine(line);
    }
  }
  let pageEditor = $state<TextEditor>();
  let sectionEditor = $state<TextEditor>();
  let finishingScan = $state<ScanView>();
  /** The Details sheet is open (Finishing). */
  let showDetails = $state(false);
  /** The export dialog is open (Finishing). */
  let exportOpen = $state(false);
  let pageScan = $state<ScanView>();

  // MARK: Image areas

  /** The image area selected: on the scan, by the text cursor on its tag, or in the preview. */
  let selectedArea = $state<string | null>(null);
  /** A tag in the text without an area, the cursor on it: the next area drawn gets its id. */
  let waitingTag: string | null = null;

  const scanView = () => (finishing ? finishingScan : pageScan);

  $effect(() => {
    // Another page shown: an area of the page before isn't selected any more.
    const d = detail;
    if (d && d.id === selected && selectedArea && !d.areas.some((a) => a.id === selectedArea)) selectedArea = null;
  });

  /** The text cursor went onto an image tag (or off one): its area is selected and its page
   * shown; a tag without an area waits for one to be drawn on the scan. */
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
    if (finishing && doc) return doc.view.figures.find((f) => f.id === id)?.page ?? null;
    return detail?.areas.some((a) => a.id === id) ? detail.id : null;
  }

  function showPage(id: string) {
    if (finishing && doc) {
      const number = doc.view.pages.indexOf(id) + 1;
      if (number) cursorPage(number);
    } else {
      selected = id;
      extra = [];
    }
  }

  async function areaDrawn(quad: Quad | null) {
    const d = detail, tag = waitingTag;
    waitingTag = null;
    if (!quad || !d) return;
    await run(async () => { selectedArea = await api.addFigure(d.set, d.id, quad, tag, t("image-area-caption")); });
  }

  /** Add Image: a tag at the cursor, and its area drawn on the scan next. */
  function addImage(editor: TextEditor | undefined) {
    const used = new Set([...(doc?.view.figures.map((f) => f.id) ?? []), ...(detail?.areas.map((a) => a.id) ?? [])]);
    const letters = "abcdefghijkmnpqrstuvwxyz23456789";
    let id = "";
    do id = Array.from({ length: 6 }, () => letters[Math.floor(Math.random() * letters.length)]).join(""); while (used.has(id));
    editor?.insertLine(`![${t("image-area-caption")}](figure:${id})`);
    waitingTag = id;
    scanView()?.startDrawing();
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
        if (doc?.set === set) { places = found; syncScan(); }
      } catch {
        places = [];
      }
    }, now ? 0 : 700);
  }

  let pageTimer: ReturnType<typeof setTimeout> | undefined;
  /** The text (or preview) scrolled: the scan shows the reading line's page, at its place. */
  function syncScan() {
    const source = showPreview ? preview : documentEditor;
    if (!finishing || !doc || !source || !places.length) return;
    const { top, height, visible } = source.scrollState();
    const at = readingLine(top, height, visible);
    const found = follow(places, (line) => source.lineTop(line), top + at * visible, height);
    if (!found) return;
    const id = doc.view.pages[found.page - 1];
    if (id && id !== followed) {
      // Another page: once the scrolling slows down, so pages flown past aren't loaded.
      clearTimeout(pageTimer);
      pageTimer = setTimeout(() => { finishingScan?.follow(found.y, at, false); cursorPage(found.page); }, 120);
      return;
    }
    clearTimeout(pageTimer);
    finishingScan?.follow(found.y, at);
  }

  const finishing = $derived(current?.stage === "finishing" && current.combined);

  async function loadDocument(whole: boolean) {
    if (!current?.combined) { doc = null; return; }
    const set = current.id;
    const view = await api.document(set);
    if (current?.id !== set) return;
    doc = { set, view };
    docText = view.text;
    if (whole) docRevision++;
    refreshPlaces(true);
    if (pendingJump) { const id = pendingJump; pendingJump = null; jumpTo(id); }
  }

  $effect(() => {
    // Entering Finishing, or another set in it: its document.
    if (finishing && current && doc?.set !== current.id) void run(() => loadDocument(false));
  });

  /** Goes to page `id`'s marker in the document text. */
  function jumpTo(id: string) {
    if (!doc) return;
    const number = doc.view.pages.indexOf(id) + 1;
    followed = id;
    if (!number) return;
    if (showPreview) { preview?.scrollToPage(number); return; }
    const line = markerLineOf(docText.split("\n"), number);
    if (line !== null) docJump = { line, n: ++jumps };
  }

  /** The cursor went into marker `number`'s section: the scan shows that page. */
  function cursorPage(number: number) {
    const id = doc?.view.pages[number - 1];
    if (!id || !current?.pages.some((p) => p.id === id)) return;
    followed = id;
    selected = id;
    extra = [];
  }

  $effect(() => {
    // A page chosen in the list while in Finishing: go to its place in the text.
    if (finishing && selected && selected !== followed && doc?.set === current?.id) jumpTo(selected);
  });

  function switchStage(stage: SetStage) {
    if (!current || stage === current.stage) return;
    if (stage === "finishing" && !current.combined) { dialog = { kind: "combine" }; return; }
    const set = current.id;
    void run(() => api.setStage(set, stage));
  }

  /** From a page's read-only section in Pages to its place in the document text. */
  function editInDocument(page: PageDetail) {
    pendingJump = page.id;
    followed = page.id;
    void run(async () => {
      await api.setStage(page.set, "finishing");
      if (doc?.set === page.set) { pendingJump = null; jumpTo(page.id); }
    });
  }

  function documentChange(change: (set: SetId) => Promise<void>) {
    if (current) { const set = current.id; void run(() => change(set)); }
  }

  // MARK: Edit > Undo and Redo

  /** The application's changes, by name: Edit > Undo's and Redo's strings. */
  const changeNames: Record<AreaAction | DocumentAction, string> = {
    add: "image-area-%-add", change: "image-area-%-change", fit: "image-area-%-fit", remove: "image-area-%-remove",
    combineAgain: "document-%-combine-again",
    addToDocument: "document-%-add",
    removeFromDocument: "document-%-remove",
    reorderDocument: "document-%-reorder",
    fillGaps: "document-%-fill-gaps",
    readAgain: "document-%-read-again",
    rescan: "document-%-rescan",
    improveWithAi: "document-%-improve",
  };

  /** Bumped when the focus or the typing changes: Undo's name may follow. */
  let focusChanged = $state(0);
  let undoNamed = "";
  $effect(() => {
    void focusChanged;
    const { undo: undoing, redo: redoing } = undoTarget();
    const name = (which: "undo" | "redo", target: "own" | "app", action: AreaAction | DocumentAction | null | undefined) =>
      target === "app" && action ? t(changeNames[action].replace("%", which)) : t(`edit-${which}`);
    const names = [name("undo", undoing, current?.undo), name("redo", redoing, current?.redo)];
    if (names.join("\n") === undoNamed) return;
    undoNamed = names.join("\n");
    void api.nameUndo(names[0], names[1]).catch(() => {});
  });

  /** The menu bar's items, by id; each one's words are `menu-<id>`. */
  const MENU_ITEMS = [
    "about", "settings", "manage-languages", "services", "hide", "hide-others", "show-all", "quit",
    "file", "new-set", "import-images", "close-window", "edit", "undo", "redo", "cut", "copy", "paste", "select-all", "find", "spelling", "next-unknown-word",
    "view", "fullscreen", "window", "minimize", "zoom", "bring-all-to-front", "help", "website",
  ];
  // The menu bar follows the UI's language; `{app}` is filled in with the application's name.
  $effect(() => {
    const words = Object.fromEntries(MENU_ITEMS.map((id) => [id, t(`menu-${id}`, { app: "{app}" })]));
    void api.setMenus(words).catch(() => {});
  });

  /** Whether a sheet or dialog is over the window: its fields undo their own typing only. */
  const covered = () => !!(dialog || menu || settingsOpen || aboutOpen || manager || filling || showDetails || exportOpen);

  setAppHistory({
    undo: () => { if (current?.undo && !covered()) documentChange(api.undo); },
    redo: () => { if (current?.redo && !covered()) documentChange(api.redo); },
  });

  /** Edit > Find: in the text with the focus, else the one shown. */
  /** Unknown words in the page's text and in the document text, as their editors count them. */
  let pageUnknown = $state(0);
  let docUnknown = $state(0);

  /** Next Unknown Word (⌘;): in the text being worked on, the next word the spelling doesn't know. */
  function nextUnknownWord() {
    if (covered()) return;
    (finishing ? (showPreview ? undefined : documentEditor) : pageEditor)?.nextUnknown();
  }

  function findHere() {
    const view = editorOf(document.activeElement);
    if (view) { openSearchPanel(view); return; }
    if (covered()) return;
    (finishing ? (showPreview ? undefined : documentEditor) : (sectionEditor ?? pageEditor))?.find();
  }

  /** The boundary last selected, so each check is selected once. */
  let boundaryShown = 0;
  let selectRange = $state<{ from: number; to: number; n: number } | null>(null);
  $effect(() => {
    // A section replaced while a paragraph ran across its start: select the text around it.
    const b = current?.document?.boundary;
    if (!finishing || !b || b.n === boundaryShown || doc?.set !== current?.id) return;
    boundaryShown = b.n;
    if (showPreview) void togglePreview();
    selectRange = { from: b.from, to: b.to, n: b.n };
  });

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
  }

  async function loadLanguages() {
    languages = await api.languages();
  }

  async function openSet(id: SetId | null) {
    await api.flushDrafts();
    doc = null;
    showPreview = false;
    followed = null;
    pendingJump = null;
    if (id === null) { current = null; selected = null; extra = []; return; }
    const view = await api.openSet(id);
    current = view;
    extra = [];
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
        if (improvingPage === d.id && d.improving === null && d.aiText !== null) compare = true;
        improvingPage = d.improving !== null ? d.id : null;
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
        if (e.set === current?.id) void run(reloadSet);
        break;
      case "page":
        if (e.set === current?.id && e.page === selected) void loadDetail();
        break;
      case "document":
        if (e.set === current?.id) {
          if (doc?.set === e.set) void run(() => loadDocument(true));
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
            if (e.select) { selected = e.page; extra = []; }
          });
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
      // No language packs yet: start with them, the UI's language ticked.
      if (!downloaded.length && !reading?.waiting.some((w) => w.downloading !== null)) {
        manager = { preselect: [languages.some((l) => l.tag === locale()) ? locale() : "en"] };
      }
    });
    const menuEvents = listen<string>("scanman-menu", (e) => {
      if (e.payload === "manage-languages") manager = {};
      if (e.payload === "settings") settingsOpen = true;
      if (e.payload === "about") aboutOpen = true;
      if (e.payload === "new-set" && !covered()) void newSet();
      if (e.payload === "undo" || e.payload === "redo") menuUndo(e.payload === "redo");
      if (e.payload === "find") findHere();
      if (e.payload === "import-images" && !covered()) void chooseImages();
      if (e.payload === "next-unknown-word") nextUnknownWord();
    });
    const drops = getCurrentWebview().onDragDropEvent((e) => fileDrag(e.payload));
    return () => {
      void unlisten.then((f) => f());
      void menuEvents.then((f) => f());
      void drops.then((f) => f());
    };
  });

  // MARK: Actions

  const selectedRow = $derived(current?.pages.find((p) => p.id === selected) ?? null);
  /** Pages Improve All would send: without AI text, and with it (only if asked). */
  const aiCounts = $derived.by(() => {
    const ready = (current?.pages ?? []).filter((p) => !p.improving && p.status.kind !== "imageMissing");
    return { need: ready.filter((p) => !p.ai).length, done: ready.filter((p) => p.ai).length };
  });
  const showAi = $derived(compare && detail !== null && detail.aiText !== null && detail.improving === null);

  async function newSet() {
    // The last language used if its pack is still there, else the first downloaded one.
    const last = await api.lastLanguage();
    const usable = (last === "und" && downloaded.length >= 2) || downloaded.some((l) => l.tag === last);
    dialog = { kind: "newSet", name: "", language: usable ? last : (downloaded[0]?.tag ?? "") };
  }

  function setMenu(set: SetRow, x: number, y: number) {
    menu = {
      x, y,
      items: [
        { label: t("set-rename"), action: () => (dialog = { kind: "renameSet", set, name: set.name }) },
        { label: t("set-delete"), action: () => (dialog = { kind: "deleteSet", set }), danger: true, separator: true },
      ],
    };
  }

  function pageMenu(page: PageRow, x: number, y: number) {
    if (!current) return;
    const set = current.id, last = current.pages.length;
    const many = extra.length > 0;
    const indices = () => current!.pages.flatMap((p, i) => (p.id === selected || extra.includes(p.id) ? [i] : []));
    menu = {
      x, y,
      items: [
        { label: t("page-read-again"), action: () => readAgain(page), disabled: many || page.status.kind === "imageMissing" },
        { label: t("page-rotate-left"), action: () => run(() => api.rotatePage(set, page.id, false)), disabled: many || page.status.kind === "imageMissing", separator: true },
        { label: t("page-rotate-right"), action: () => run(() => api.rotatePage(set, page.id, true)), disabled: many || page.status.kind === "imageMissing" },
        { label: t("page-rescan"), action: () => rescan(page), disabled: many || scanner?.status.kind !== "ready" },
        { label: t("page-move-first"), action: () => run(() => api.movePages(set, indices(), 0)), separator: true },
        { label: t("page-move-last"), action: () => run(() => api.movePages(set, indices(), last)) },
        { label: t("page-remove"), action: () => (dialog = { kind: "removePage", page }), disabled: many, danger: true, separator: true },
      ],
    };
  }

  // MARK: Importing image files

  /** Import Images…: the files chosen go to the end of the set. */
  async function chooseImages() {
    if (!current) return;
    const set = current.id;
    const paths = await api.chooseImages(t("import-images-prompt"), t("import-images-kind"));
    if (paths.length) await run(() => api.importImages(set, paths, null));
  }

  /** Image files dragged over the window: where in the page list they'd go (null: the end). */
  let fileDrop = $state<{ at: number | null } | null>(null);

  function dropIndex(x: number, y: number): number | null {
    const list = document.querySelector<HTMLElement>(".pages .list");
    const r = list?.getBoundingClientRect();
    if (!list || !r || x < r.left || x > r.right || y < r.top || y > r.bottom) return null;
    const items = [...list.querySelectorAll<HTMLElement>("[data-page]")];
    const i = items.findIndex((item) => { const b = item.getBoundingClientRect(); return y < b.top + b.height / 2; });
    return i < 0 ? items.length : i;
  }

  function fileDrag(e: DragDropEvent) {
    if (!current || covered()) { fileDrop = null; return; }
    if (e.type === "leave") { fileDrop = null; return; }
    // The position is in the window's physical pixels.
    const at = e.type === "enter" || e.type === "over" || e.type === "drop"
      ? dropIndex(e.position.x / devicePixelRatio, e.position.y / devicePixelRatio) : null;
    if (e.type === "drop") {
      fileDrop = null;
      const set = current.id;
      if (e.paths.length) void run(() => api.importImages(set, e.paths, at));
    } else {
      fileDrop = { at };
    }
  }

  function scan() {
    if (current && scanner?.status.kind === "ready") void run(() => api.scan(current!.id, null));
  }

  /** Read Again: the recognized text replaces the page's own, after asking if it was typed. */
  function readAgain(page: PageRow) {
    if (!current) return;
    if (page.inDocument) dialog = { kind: "intoDocument", what: "readAgain", page };
    else if (page.typed) dialog = { kind: "readAgain", page };
    else void run(() => api.readPage(current!.id, page.id));
  }

  function rescan(page: PageRow) {
    if (!current) return;
    if (page.inDocument) dialog = { kind: "intoDocument", what: "rescan", page };
    else if (page.typed) dialog = { kind: "rescan", page };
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
        case "removePage":
          if (current) await api.removePage(current.id, d.page.id);
          break;
        case "rescan":
          if (current) await api.scan(current.id, d.page.id);
          break;
        case "readAgain":
          if (current) await api.readPage(current.id, d.page.id);
          break;
        case "intoDocument":
          if (!current) break;
          if (d.what === "readAgain") await api.readPage(current.id, d.page.id);
          else if (d.what === "rescan") await api.scan(current.id, d.page.id);
          else await api.improveWithAi(current.id, d.page.id);
          break;
        case "useAi":
          await api.useAiText(d.page.set, d.page.id);
          if (d.fill && d.page.aiText !== null) filling = { page: d.page, text: d.page.aiText };
          break;
        case "improveAll":
          if (current) await api.improveAllWithAi(current.id, d.again);
          break;
        case "combine":
          if (current) await api.setStage(current.id, "finishing");
          break;
        case "combineAgain":
          if (current) await api.combineAgain(current.id);
          break;
      }
    });
  }

  function improve(page: PageDetail) {
    const row = current?.pages.find((p) => p.id === page.id);
    if (row?.inDocument) dialog = { kind: "intoDocument", what: "ai", page: row };
    else void run(() => api.improveWithAi(page.set, page.id));
  }

  function useAi(page: PageDetail, fill = false) {
    if (page.typed && page.text !== page.aiText) { dialog = { kind: "useAi", page, fill }; return; }
    void run(async () => {
      await api.useAiText(page.set, page.id);
      if (fill && page.aiText !== null) filling = { page, text: page.aiText };
    });
  }

  /** The ▾ of the AI button once the page has AI text: Improve with AI Again. */
  function aiMenu(page: PageDetail, button: HTMLElement) {
    const r = button.getBoundingClientRect();
    menu = {
      x: r.left, y: r.bottom + 2,
      items: [{ label: t("ai-improve-again"), action: () => improve(page), disabled: page.status.kind === "imageMissing" }],
    };
  }

  function fillGaps(page: PageDetail) {
    filling = page.section !== null ? { page, text: page.section, section: true } : { page, text: page.text };
  }

  async function filled(text: string) {
    const f = filling;
    filling = null;
    if (!f) return;
    await run(async () => {
      if (f.section) await api.setDocumentSection(f.page.set, f.page.id, text);
      else await api.fillPageGaps(f.page.set, f.page.id, text);
    });
  }

  function key(e: KeyboardEvent) {
    focusChanged++;
    const target = e.target instanceof Element ? e.target : null;
    if (e.metaKey && e.key.toLowerCase() === "z" && !e.defaultPrevented && !isField(target) && !editorOf(target) && !covered()) {
      // Outside the texts: the application's last change.
      e.preventDefault();
      keyAppUndo(e.shiftKey);
      return;
    }
    if (dialog || menu || settingsOpen || aboutOpen || manager || filling) return;
    if (e.metaKey && e.shiftKey && e.key.toLowerCase() === "s") { e.preventDefault(); scan(); }
    const inList = (e.target as HTMLElement | null)?.closest?.(".pages");
    if (inList && (e.key === "Backspace" || e.key === "Delete") && selectedRow && !extra.length) {
      e.preventDefault();
      dialog = { kind: "removePage", page: selectedRow };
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

{#snippet label(icon: string, text: string)}<span class="ic" aria-hidden="true">{icon}</span><span class="label">{text}</span>{/snippet}

{#snippet unknownButton(count: number, editor: () => TextEditor | undefined)}
  {#if count > 0}
    <button class="unknown" title={t("spelling-next-help")} aria-label={t("spelling-unknown", { count })} onclick={() => editor()?.nextUnknown()}>
      <span class="ic" aria-hidden="true"><span class="squiggle">abc</span> {count}</span><span class="label">{t("spelling-unknown", { count })}</span>
    </button>
  {/if}
{/snippet}

{#snippet findButton(editor: () => TextEditor | undefined)}
  <button class="find" title={t("find-help")} aria-label={t("find-and-replace")} onclick={() => editor()?.find()}>
    <svg width="16" height="16" viewBox="0 0 16 16" aria-hidden="true">
      <circle cx="6.5" cy="6.5" r="4.6" fill="none" stroke="currentColor" stroke-width="1.6" />
      <path d="M10 10l4.4 4.4" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" />
    </svg>
  </button>
{/snippet}

<svelte:window onkeydown={key} onfocusin={() => focusChanged++} onfocusout={() => focusChanged++} onkeyup={() => focusChanged++} />

<div class="window">
  <Sidebar {sets} selected={current?.id ?? null} {reading}
    onselect={(id) => run(() => openSet(id))} onnew={newSet} onmenu={setMenu}
    ondownload={download} />

  {#if current}
    <section class="pages" class:file-drop={fileDrop !== null}>
      <div class="pages-header">
        <span class="muted" title={t("drag-help")}>{t("set-pages", { count: current.pages.length })}</span>
        <button class="plain import" title={t("import-images-help")} aria-label={t("import-images")} onclick={chooseImages}>＋</button>
      </div>
      {#if current.pages.length}
        <PageList set={current.id} pages={current.pages} bind:selected bind:extra fileDropAt={fileDrop?.at ?? null}
          onmove={(from, to) => run(() => api.movePages(current!.id, from, to))} onmenu={pageMenu} />
      {:else}
        <div class="placeholder small">
          <p><strong>{t("no-pages")}</strong></p>
          <p class="muted">{t("no-pages-help")}</p>
        </div>
      {/if}
      {#if current.stage === "pages" && current.allChecked && !current.combined}
        <div class="finish">
          <button class="primary" title={t("stage-continue-help")} onclick={() => switchStage("finishing")}>{t("stage-continue")} →</button>
        </div>
      {/if}
    </section>

    <main>
      <header class="toolbar" use:packed>
        <h2 title={current.name}>{current.name}</h2>
        <div class="stages" role="tablist" aria-label={t("stage-label")}>
          <button role="tab" aria-selected={current.stage === "pages"} class:on={current.stage === "pages"}
            title={t("stage-pages-help")} onclick={() => switchStage("pages")}>{t("stage-pages")}</button>
          <button role="tab" aria-selected={current.stage === "finishing"} class:on={current.stage === "finishing"}
            title={t("stage-finishing-help")} disabled={!current.pages.length && !current.combined}
            onclick={() => switchStage("finishing")}>{t("stage-finishing")}</button>
        </div>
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
        {#if finishing}
          <button class="primary" title={t("export-help")} aria-label={t("export")} onclick={() => (exportOpen = true)}>{@render label("↗", t("export"))}</button>
        {:else if current.aiLeft > 0}
          <span class="ai-progress"><span class="ai-spark">✦</span> {t("ai-queue", { count: current.aiLeft })}</span>
          <button title={t("ai-stop-help")} onclick={() => run(() => api.stopImprovingAll(current!.id))}>{t("ai-stop")}</button>
        {:else}
          <button class="ai" title={t("ai-improve-all-help")} aria-label={t("ai-improve-all")} disabled={!aiCounts.need && !aiCounts.done}
            onclick={() => (dialog = { kind: "improveAll", again: false })}>✦ <span class="label">{t("ai-improve-all")}</span></button>
        {/if}
        {#if !finishing}
          <ScanButton {scanner} hasPages={current.pages.length > 0} onscan={scan} oncancel={() => run(api.cancelScan)}
            onsettings={(dpi, color, id) => run(() => api.setScanSettings(dpi, color, id))} />
        {/if}
      </header>

      {#each errors as error (error.id)}
        <div class="error" role="alert" title={t("error-details", { detail: error.detail })}>
          <span>{errorText(error)}</span>
          <button class="plain" aria-label={t("close")} onclick={() => (errors = errors.filter((x) => x.id !== error.id))}>✕</button>
        </div>
      {/each}

      {#if finishing}
        {@const state = current.document}
        <div class="page" class:splitting bind:this={pageView}
          style:grid-template-columns="minmax(0, {split}fr) minmax(0, {1 - split}fr)">
          <section class="scan-pane">
            <div class="page-bar" use:packed>
              {#if detail && selectedRow}
                {@const marker = doc ? doc.view.pages.indexOf(detail.id) + 1 : 0}
                <StatusIcon status={detail.status} />
                <strong>{t("page-number", { number: marker || detail.number })}</strong>
                {#if !marker}<span class="muted status">{t("document-page-not-in")}</span>{/if}
              {/if}
              <div class="spacer"></div>
            </div>
            <div class="scan-area">
              {#if detail && selectedRow && detail.status.kind !== "imageMissing"}
                <ScanView bind:this={finishingScan} src={pageImageUrl(detail.set, detail.id, detail.version)} alt={t("page-image-alt", { number: detail.number })}
                  edges={null} rect={detail.rect} fit={detail.fit} areaEditable={false} onrect={() => {}} onreset={() => {}}
                  areas={detail.areas} {selectedArea} onareaselect={(id) => (selectedArea = id)} onareadraw={areaDrawn}
                  onareachange={(id, quad) => run(() => api.updateFigure(detail!.set, detail!.id, id, quad))}
                  onarearemove={(id) => { selectedArea = null; void run(() => api.removeFigure(detail!.set, detail!.id, id)); }}
                  onareafit={(id) => api.fitFigure(detail!.set, detail!.id, id).catch((e) => { report(e); return true; })} />
              {:else if detail}
                <div class="placeholder"><p class="muted">{t("image-missing-detail")}</p></div>
              {/if}
            </div>
          </section>
          <section class="text-pane">
            <div class="page-bar" use:packed>
              <strong>{t("document-title")}</strong>
              <div class="spacer"></div>
              {#if !showPreview}
                <button title={t("image-add-help")} aria-label={t("image-add")} onclick={() => addImage(documentEditor)}>{@render label("＋▢", t("image-add"))}</button>
                <div class="group" role="group" aria-label={t("text-correcting")}>
                  {@render findButton(() => documentEditor)}{@render unknownButton(docUnknown, () => documentEditor)}
                </div>
              {/if}
              <button title={t("details-help")} aria-label={t("details")} onclick={() => (showDetails = true)}>{@render label("ⓘ", t("details"))}</button>
              <button class:on={showPreview} title={t("preview-help")} aria-label={t("preview")} onclick={togglePreview}>{@render label("◫", t("preview"))}</button>
              <button title={t("document-combine-again-help")} aria-label={t("document-combine-again")}
                onclick={() => (dialog = { kind: "combineAgain" })}>{@render label("⟲", t("document-combine-again"))}</button>
            </div>
            {#if state?.newPages}
              <div class="banner">
                <span>{t("document-new-pages", { count: state.newPages })}</span>
                <button title={t("document-add-help")} onclick={() => documentChange(api.addToDocument)}>{t("document-add")}</button>
              </div>
            {/if}
            {#if state?.removedPages}
              <div class="banner">
                <span>{t("document-removed-pages", { count: state.removedPages })}</span>
                <button title={t("document-remove-help")} onclick={() => documentChange(api.removeFromDocument)}>{t("document-remove")}</button>
              </div>
            {/if}
            {#if state?.orderChanged}
              <div class="banner">
                <span>{t("document-order-changed")}</span>
                <button title={t("document-reorder-help")} onclick={() => documentChange(api.reorderDocument)}>{t("document-reorder")}</button>
              </div>
            {/if}
            <div class="text-area">
              {#if doc && doc.set === current.id && showPreview}
                <Preview bind:this={preview} set={doc.set} text={docText} figures={doc.view.figures} startLine={previewStart}
                  onpage={(number) => { if (!places.length) cursorPage(number); }} onscroll={syncScan}
                  onfigure={(id) => tagAtCursor(id)} />
              {/if}
              {#if doc && doc.set === current.id}
                <div class="editor-holder" class:hidden={showPreview}>
                <TextEditor bind:this={documentEditor} pageKey={`document/${doc.set}`} text={doc.view.text} empty={t("document-empty")}
                  figures={doc.view.figures.map((f) => f.id)}
                  markers={(number) => t("document-page-marker", { number })} oncursor={cursorPage} ontag={tagAtCursor}
                  jump={docJump} revision={docRevision} select={selectRange} spelling={speller(doc.set, null)} onunknown={(n) => (docUnknown = n)}
                  onscroll={() => { if (!showPreview) syncScan(); }}
                  onchange={(text) => { docText = text; refreshPlaces(); const set = doc!.set; void run(() => api.editDocumentText(set, text)); }} />
                </div>
              {/if}
            </div>
            <p class="caption muted" title={t("document-markers-help")}>{t("document-markers-help")}</p>
          </section>
          <div class="divider" style:left="{split * 100}%" role="separator" aria-orientation="vertical"
            aria-valuenow={Math.round(split * 100)} title={t("split-help")}
            onpointerdown={splitDown} onpointermove={splitMove} onpointerup={splitUp} onpointercancel={splitUp}
            ondblclick={resetSplit}></div>
        </div>
      {:else if detail && selectedRow}
        <div class="page" class:splitting bind:this={pageView}
          style:grid-template-columns="minmax(0, {split}fr) minmax(0, {1 - split}fr)">
          <section class="scan-pane">
            <div class="page-bar" use:packed>
              <StatusIcon status={detail.status} />
              <strong>{t("page-number", { number: detail.number })}</strong>
              {#if detail.status.kind !== "ok"}<span class="muted status">{statusText(detail.status)}</span>{/if}
              <div class="spacer"></div>
              <button class="plain icon" title={t("page-rotate-left")} aria-label={t("page-rotate-left")}
                disabled={detail.status.kind === "imageMissing"} onclick={() => run(() => api.rotatePage(detail!.set, detail!.id, false))}>↺</button>
              <button class="plain icon" title={t("page-rotate-right")} aria-label={t("page-rotate-right")}
                disabled={detail.status.kind === "imageMissing"} onclick={() => run(() => api.rotatePage(detail!.set, detail!.id, true))}>↻</button>
              <button disabled={scanner?.status.kind !== "ready"} title={t("page-rescan")} aria-label={t("page-rescan")}
                onclick={() => rescan(selectedRow!)}>{@render label("⎙", t("page-rescan"))}</button>
            </div>
            <div class="scan-area">
              {#if detail.status.kind === "imageMissing"}
                <div class="placeholder"><p class="muted">{t("image-missing-detail")}</p></div>
              {:else}
                <ScanView bind:this={pageScan} src={pageImageUrl(detail.set, detail.id, detail.version)} alt={t("page-image-alt", { number: detail.number })}
                  edges={detail.edges} rect={detail.rect} fit={detail.fit}
                  areas={detail.areas} {selectedArea} onareaselect={(id) => (selectedArea = id)} onareadraw={areaDrawn}
                  onareachange={(id, quad) => run(() => api.updateFigure(detail!.set, detail!.id, id, quad))}
                  onarearemove={(id) => { selectedArea = null; void run(() => api.removeFigure(detail!.set, detail!.id, id)); }}
                  onareafit={(id) => api.fitFigure(detail!.set, detail!.id, id).catch((e) => { report(e); return true; })}
                  onrect={(rect) => run(() => api.setPageRect(detail!.set, detail!.id, rect))}
                  onreset={() => run(() => api.resetPageRect(detail!.set, detail!.id))} />
              {/if}
            </div>
            <IssueList page={detail} ondismiss={(i, d) => run(() => api.setIssueDismissed(detail!.set, detail!.id, i, d))}
              onimprove={() => improve(detail!)} />
          </section>
          <section class="text-pane">
            {#if detail.section !== null}
              <div class="page-bar" use:packed>
                <strong>{t("text-title")}</strong>
                <span class="muted status optional" title={t("section-help")}>{t("section-caption")}</span>
                <div class="spacer"></div>
                <div class="group" role="group" aria-label={t("text-correcting")}>
                  {@render findButton(() => sectionEditor)}
                  {#if gaps.count(detail.section) > 0}
                    <button title={t("section-fill-gaps-help")} aria-label={t("gaps-fill", { count: gaps.count(detail.section) })}
                      disabled={detail.status.kind === "imageMissing"}
                      onclick={() => fillGaps(detail!)}>{@render label(`[…] ${gaps.count(detail.section)}`, t("gaps-fill", { count: gaps.count(detail.section) }))}</button>
                  {/if}
                </div>
                {#if detail.improving !== null}
                  <span class="ai-progress"><span class="ai-spark">✦</span>
                    {detail.improving ? t("ai-improving", { chars: detail.improving }) : t("ai-improving-start")}</span>
                  <button onclick={() => run(() => api.cancelAi(detail!.set, detail!.id))}>{t("cancel")}</button>
                {:else}
                  <div class="group" role="group" aria-label={t("text-reading")}>
                    <button title={t("section-read-again-help")} aria-label={t("page-read-again")}
                      disabled={detail.status.kind === "imageMissing" || detail.status.kind === "reading"}
                      onclick={() => readAgain(selectedRow!)}>{@render label("⟳", t("page-read-again"))}</button>
                    <button class="ai" title={t("section-improve-help")} aria-label={t("ai-improve")} disabled={detail.status.kind === "imageMissing"}
                      onclick={() => improve(detail!)}>✦ <span class="label">{t("ai-improve")}</span></button>
                  </div>
                {/if}
                <button class="primary" title={t("edit-in-document-help")} aria-label={t("edit-in-document")}
                  onclick={() => editInDocument(detail!)}>{@render label("→", t("edit-in-document"))}</button>
              </div>
              <div class="text-area">
                <TextEditor bind:this={sectionEditor} pageKey={`section/${detail.set}/${detail.id}`} text={detail.section} empty={t("section-empty")} readonly />
              </div>
            {:else}
            <div class="page-bar" use:packed>
              <strong>{t("text-title")}</strong>
              {#if detail.detectedLanguage}
                <span class="muted status optional">{t("detected-language", { language: languageName(detail.detectedLanguage) })}</span>
              {/if}
              <div class="spacer"></div>
              {#if !showAi || gaps.count(detail.text) > 0}
                <div class="group" role="group" aria-label={t("text-correcting")}>
                  {#if !showAi}{@render findButton(() => pageEditor)}{@render unknownButton(pageUnknown, () => pageEditor)}{/if}
                  {#if gaps.count(detail.text) > 0}
                    <button title={t("gaps-fill-help")} aria-label={t("gaps-fill", { count: gaps.count(detail.text) })}
                      disabled={detail.status.kind === "imageMissing"}
                      onclick={() => fillGaps(detail!)}>{@render label(`[…] ${gaps.count(detail.text)}`, t("gaps-fill", { count: gaps.count(detail.text) }))}</button>
                  {/if}
                </div>
              {/if}
              {#if detail.improving !== null || detail.aiWaiting}
                <span class="ai-progress"><span class="ai-spark">✦</span>
                  {detail.aiWaiting ? t("ai-waiting") : detail.improving ? t("ai-improving", { chars: detail.improving }) : t("ai-improving-start")}</span>
                <button onclick={() => run(() => api.cancelAi(detail!.set, detail!.id))}>{t("cancel")}</button>
              {:else}
                <div class="group" role="group" aria-label={t("text-reading")}>
                  <button title={t("page-read-again-help")} aria-label={t("page-read-again")}
                    disabled={detail.status.kind === "imageMissing" || detail.status.kind === "reading"}
                    onclick={() => readAgain(selectedRow!)}>{@render label("⟳", t("page-read-again"))}</button>
                  {#if detail.aiText !== null}
                    <button class="ai" class:on={showAi} title={t("ai-compare-help")} aria-label={showAi ? t("ai-compare-hide") : t("ai-compare")}
                      onclick={() => (compare = !showAi)}>✦ {@render label("⇆", showAi ? t("ai-compare-hide") : t("ai-compare"))}</button>
                    <button class="ai more" title={t("ai-more")} aria-label={t("ai-more")} aria-haspopup="menu"
                      onclick={(e) => aiMenu(detail!, e.currentTarget)}>▾</button>
                  {:else}
                    <button class="ai" title={t("ai-improve-help")} aria-label={t("ai-improve")} disabled={detail.status.kind === "imageMissing"}
                      onclick={() => improve(detail!)}>✦ <span class="label">{t("ai-improve")}</span></button>
                  {/if}
                </div>
              {/if}
            </div>
            {#if showAi}
              <div class="compare">
                <div class="column">
                  <div class="column-head">{t("ai-page-text")}</div>
                  <div class="text-area">
                    <TextEditor bind:this={pageEditor} pageKey={`${detail.set}/${detail.id}`} text={detail.text} empty={t("text-empty")}
                      spelling={speller(detail.set, detail.id)} onunknown={(n) => (pageUnknown = n)}
                      onchange={(text) => run(() => api.editPageText(detail!.set, detail!.id, text))} />
                  </div>
                </div>
                <div class="column ai-column">
                  <div class="column-head"><span class="ai-spark">✦</span> {t("ai-text")}<div class="spacer"></div>
                    {#if gaps.count(detail.aiText ?? "") > 0 && detail.status.kind !== "imageMissing"}
                      <button class="ai" title={t("ai-fill-gaps-help")} onclick={() => useAi(detail!, true)}>
                        {t("ai-fill-gaps", { count: gaps.count(detail.aiText ?? "") })}</button>
                    {/if}
                    <button class="ai-primary" title={t("ai-use-help")} disabled={detail.aiText === detail.text}
                      onclick={() => useAi(detail!)}>{t("ai-use")}</button></div>
                  <div class="ai-text">{detail.aiText}</div>
                </div>
              </div>
            {:else}
              <div class="text-area">
                <TextEditor bind:this={pageEditor} pageKey={`${detail.set}/${detail.id}`} text={detail.text} empty={t("text-empty")}
                  spelling={speller(detail.set, detail.id)} onunknown={(n) => (pageUnknown = n)}
                  figures={detail.areas.map((a) => a.id)} ontag={tagAtCursor}
                  onchange={(text) => run(() => api.editPageText(detail!.set, detail!.id, text))} />
              </div>
            {/if}
            {/if}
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
          <button class="plain" aria-label={t("close")} onclick={() => (errors = errors.filter((x) => x.id !== error.id))}>✕</button>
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
    onclose={() => (manager = null)} />
{/if}

{#if filling}
  <GapFiller page={filling.page} text={filling.text} ondone={filled} oncancel={() => (filling = null)} />
{/if}

{#if aboutOpen}
  <About onclose={() => (aboutOpen = false)} />
{/if}

{#if settingsOpen}
  <Settings {scanner} {languages} onclose={() => (settingsOpen = false)}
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
{:else if dialog?.kind === "removePage"}
  <Dialog title={t("page-remove-title", { number: dialog.page.number })} detail={t("page-remove-detail")} confirm={t("remove")}
    confirmKind="danger" onconfirm={confirmDialog} oncancel={() => (dialog = null)} />
{:else if dialog?.kind === "improveAll"}
  {@const count = aiCounts.need + (dialog.again ? aiCounts.done : 0)}
  <Dialog title={t("ai-improve-all-title", { count })} detail={t("ai-improve-all-detail")} confirm={t("ai-send")}
    canConfirm={count > 0} onconfirm={confirmDialog} oncancel={() => (dialog = null)}>
    {#if aiCounts.done > 0}
      <label class="check"><input type="checkbox" bind:checked={dialog.again} />
        {t("ai-improve-all-again", { count: aiCounts.done })}</label>
    {/if}
  </Dialog>
{:else if dialog?.kind === "useAi"}
  <Dialog title={t("ai-use-title", { number: dialog.page.number })} detail={t("ai-use-detail")} confirm={t("ai-replace")}
    onconfirm={confirmDialog} oncancel={() => (dialog = null)} />
{:else if dialog?.kind === "combine"}
  <Dialog title={t("combine-title")} detail={t("combine-detail")} confirm={t("combine-confirm")}
    onconfirm={confirmDialog} oncancel={() => (dialog = null)} />
{:else if dialog?.kind === "combineAgain"}
  <Dialog title={t("combine-again-title")} detail={t("combine-again-detail")} confirm={t("document-combine-again")}
    confirmKind="danger" onconfirm={confirmDialog} oncancel={() => (dialog = null)} />
{:else if dialog?.kind === "intoDocument"}
  {@const number = dialog.page.number}
  <Dialog title={t(`into-document-${dialog.what === "ai" ? "ai" : dialog.what === "rescan" ? "rescan" : "read"}-title`, { number })}
    detail={t(`into-document-${dialog.what === "ai" ? "ai" : dialog.what === "rescan" ? "rescan" : "read"}-detail`, { number })}
    confirm={dialog.what === "ai" ? t("ai-send") : dialog.what === "rescan" ? t("rescan") : t("page-read-again")}
    onconfirm={confirmDialog} oncancel={() => (dialog = null)} />
{:else if dialog?.kind === "readAgain"}
  <Dialog title={t("page-read-again-title", { number: dialog.page.number })} detail={t("page-read-again-detail")} confirm={t("ai-replace")}
    onconfirm={confirmDialog} oncancel={() => (dialog = null)} />
{:else if dialog?.kind === "rescan"}
  <Dialog title={t("page-rescan-title", { number: dialog.page.number })} detail={t("page-rescan-detail")} confirm={t("rescan")}
    onconfirm={confirmDialog} oncancel={() => (dialog = null)} />
{/if}

{#if exportOpen && current}
  <ExportDialog set={current.id} onclose={() => (exportOpen = false)} />
{/if}

{#if showDetails && current}
  <DetailsSheet set={current.id} onclose={() => (showDetails = false)} />
{/if}

<style>
  .window { display: grid; grid-template-columns: 230px 180px 1fr; height: 100%; }
  .window:has(> main:nth-child(2)) { grid-template-columns: 230px 1fr; }
  .pages { display: flex; flex-direction: column; min-height: 0; border-right: 1px solid var(--line); background: var(--panel); }
  .pages-header { padding: 10px 10px 4px 14px; font-size: 12px; display: flex; align-items: center; justify-content: space-between; min-height: 22px; }
  .pages-header .import { font-size: 14px; line-height: 1; padding: 2px 6px; color: var(--accent); }
  .pages.file-drop { box-shadow: inset 0 0 0 2px var(--accent); }
  .pages :global(.list) { flex: 1; min-height: 0; }
  main { display: flex; flex-direction: column; min-width: 0; min-height: 0; }
  .toolbar { display: flex; align-items: center; gap: 12px; padding: 8px 12px; border-bottom: 1px solid var(--line); min-height: 34px; }
  .toolbar h2 { margin: 0; font-size: 15px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; min-width: 60px; }
  .language { display: flex; align-items: center; gap: 6px; white-space: nowrap; }
  .hint-inline { color: var(--muted); font-size: 12px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; min-width: 0; max-width: 300px; }
  .hint-inline.warn { color: var(--warning); }
  .spacer { flex: 1; }
  .error { display: flex; align-items: center; gap: 8px; margin: 8px 12px 0; padding: 6px 6px 6px 12px; border-radius: 7px; background: #fdeceb; color: #8c1d17; border: 1px solid #f3c3c0; }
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
  .squiggle { text-decoration: underline wavy #d1342c; text-underline-offset: 3px; text-decoration-skip-ink: none; }
  .page-bar .optional { flex-shrink: 0; }
  .page-bar:global(.tight) .optional { display: none; }
  .page-bar:global(.compact) .ic { display: inline; }
  .page-bar:global(.compact) .label { display: none; }
  .toolbar:global(.tight) .language > .muted, .toolbar:global(.tight) .hint-inline:not(.warn) { display: none; }
  .toolbar:global(.compact) .label, .toolbar:global(.compact) :global(.status .line) { display: none; }
  .icon { font-size: 16px; padding: 1px 6px; }
  .scan-area { flex: 1; position: relative; min-height: 120px; }
  .scan-pane :global(.issues) { border-top: 1px solid var(--line); flex: none; }
  .text-area { flex: 1; position: relative; min-height: 0; }
  .ai-progress { color: var(--ai); font-size: 12px; white-space: nowrap; font-variant-numeric: tabular-nums; }
  .ai-spark { color: var(--ai); }
  .ai-progress .ai-spark { display: inline-block; animation: pulse 1.2s ease-in-out infinite; }
  @keyframes pulse { 50% { opacity: 0.3; } }
  button.ai.on { background: var(--ai-soft); }
  /* Buttons that belong together, joined. */
  .group { display: inline-flex; }
  .group > :global(button) { border-radius: 0; margin-left: -1px; }
  .group > :global(button:first-child) { border-radius: 6px 0 0 6px; margin-left: 0; }
  .group > :global(button:last-child) { border-radius: 0 6px 6px 0; }
  .group > :global(button:only-child) { border-radius: 6px; }
  .group > :global(button.ai) { position: relative; }
  .group > :global(button.more) { padding: 4px 6px; }
  :global(button.find) { display: inline-flex; align-items: center; padding: 3px 8px; }
  :global(button.find svg) { display: block; }
  .compare { flex: 1; display: grid; grid-template-columns: 1fr 1fr; min-height: 0; }
  .column { display: flex; flex-direction: column; min-width: 0; min-height: 0; }
  .column + .column { border-left: 1px solid var(--line); }
  .column-head { display: flex; align-items: center; gap: 6px; padding: 4px 10px; min-height: 26px; font-size: 12px; font-weight: 600; color: var(--muted); border-bottom: 1px solid var(--line); }
  .ai-column { background: #fcf9fe; }
  .ai-text { flex: 1; overflow: auto; padding: 14px 18px; white-space: pre-wrap; overflow-wrap: anywhere; user-select: text; -webkit-user-select: text; cursor: text;
    font-family: ui-monospace, "SF Mono", Menlo, Consolas, "DejaVu Sans Mono", monospace; font-size: 13.5px; line-height: 1.6; }
  .placeholder { flex: 1; display: flex; flex-direction: column; align-items: center; justify-content: center; text-align: center; padding: 30px; line-height: 1.4; }
  .placeholder p { margin: 0 0 6px; max-width: 380px; }
  .placeholder.small { padding: 20px 12px; }
  .field { display: grid; gap: 4px; }
  .field span { font-weight: 600; }
  .check { display: flex; gap: 6px; align-items: center; }
  .hint { margin: 0; font-size: 12px; line-height: 1.35; }
  .stages { display: flex; border: 1px solid var(--line); border-radius: 7px; overflow: hidden; flex: none; }
  .stages button { border: none; border-radius: 0; background: transparent; padding: 3px 12px; }
  .stages button + button { border-left: 1px solid var(--line); }
  .stages button.on { background: var(--accent); color: white; }
  .finish { padding: 10px; border-top: 1px solid var(--line); display: flex; justify-content: center; }
  .banner { display: flex; align-items: center; gap: 8px; margin: 6px 10px 0; padding: 4px 6px 4px 10px; border-radius: 6px;
    background: var(--panel); border: 1px solid var(--line); font-size: 12px; }
  .banner span { flex: 1; }
  .editor-holder { position: absolute; inset: 0; }
  .editor-holder.hidden { display: none; }
  button.on { background: var(--accent-soft); border-color: var(--accent); }
  .caption { margin: 0; padding: 4px 10px 6px; font-size: 11px; border-top: 1px solid var(--line); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
</style>
