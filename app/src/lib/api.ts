// The Rust side as the UI sees it: the view models of `scanman-app` (crates/scanman-app/src/
// views.rs and events.rs, camelCase), its commands, and its events.
import { invoke } from "@tauri-apps/api/core";
import { listen, type UnlistenFn } from "@tauri-apps/api/event";
import type { Appearance } from "./theme";

export type SetId = string;
export type Severity = "ok" | "warning" | "error";
export type Edge = "top" | "bottom" | "left" | "right";
export type IssueKind = "textAtEdge" | "inkAtEdge" | "tilted" | "blank" | "noText" | "hardToRead";

export interface SetRow { id: SetId; name: string; language: string; pages: number }

export type PageStatus =
  | { kind: "notRead" }
  | { kind: "reading" }
  | { kind: "waiting"; model: string }
  | { kind: "ok" }
  | { kind: "warning" }
  | { kind: "error" }
  | { kind: "imageMissing" };

/** A page's rectangle on its scan: the centre (x, y) as shares of the scan's width and
 * height, the size along its own sides as shares of the scan's width and height, turned
 * clockwise by `angle` degrees. */
export interface PageRect { x: number; y: number; width: number; height: number; angle: number }

/** Where the page's rectangle came from. */
export type PageFit = "hand" | "paper" | "text" | "whole" | "notYet";

export interface PageRow {
  id: string;
  number: number;
  version: number;
  rect: PageRect;
  status: PageStatus;
  /** Its text was typed by hand: replacing it asks first. */
  typed: boolean;
  detectedLanguage: string | null;
  ai: boolean;
  improving: boolean;
  /** In the combined document: Read Again, Improve with AI and Rescan replace its section. */
  inDocument: boolean;
}

/** Pages (scan, check, read) or Finishing (the combined document). */
export type SetStage = "pages" | "finishing";

/** A change to the whole document text, undone and redone in one step. */
export type DocumentAction =
  | "combineAgain" | "addToDocument" | "removeFromDocument" | "reorderDocument" | "fillGaps"
  | "readAgain" | "rescan" | "improveWithAi";

/** The text around a page marker to check after its section was replaced (UTF-16 offsets). */
export interface BoundaryCheck { page: number; from: number; to: number; n: number }

/** The combined document against the pages, for Finishing's banners. */
export interface DocumentState {
  newPages: number;
  removedPages: number;
  orderChanged: boolean;
  boundary: BoundaryCheck | null;
}

export interface SetView {
  id: SetId;
  name: string;
  language: string;
  pages: PageRow[];
  /** Pages Claude is reading or that wait in Improve All's queue. */
  aiLeft: number;
  stage: SetStage;
  /** The pages are combined into the document text, where their texts are edited. */
  combined: boolean;
  /** Every page is read and fine: ready for Finishing. */
  allChecked: boolean;
  document: DocumentState | null;
  /** What Edit > Undo would take back, and Redo do again. */
  undo: AreaAction | DocumentAction | null;
  redo: AreaAction | DocumentAction | null;
}

/** The combined document text; marker line N is page `pages[N - 1]`'s. */
export interface DocumentView {
  text: string;
  pages: string[];
  /** The set's image areas: a tag of another has no area. */
  figures: FigureRef[];
}

/** An image area: its page, and what changes when its picture does. */
/** Where a block of the document text starts on its page's scan (0 top, 1 bottom). */
export interface ScanPlace {
  line: number;
  page: number;
  marker: boolean;
  y: number;
}

export interface FigureRef { id: string; page: string; version: number; key: string }

export interface IssueView {
  index: number;
  kind: IssueKind;
  severity: Severity;
  edge: Edge | null;
  degrees: number | null;
  dismissed: boolean;
}

export type EdgeMarks = Record<Edge, Severity | null>;

export interface PageDetail {
  set: SetId;
  id: string;
  number: number;
  version: number;
  rect: PageRect;
  fit: PageFit;
  status: PageStatus;
  issues: IssueView[];
  edges: EdgeMarks;
  text: string;
  /** Once combined, for a page in the document: its section of the document text, read-only. */
  section: string | null;
  /** Its text was typed by hand (not taken from Claude): replacing it asks first. */
  typed: boolean;
  /** Claude's transcription, kept apart until Use AI Text. */
  aiText: string | null;
  /** While Claude reads the page: characters written so far. */
  improving: number | null;
  /** Waiting in Improve All's queue. */
  aiWaiting: boolean;
  detectedLanguage: string | null;
  /** Its image areas, on the page (shares of its width and height, origin top-left). */
  areas: Area[];
}

/** The document's details, written into the exports' metadata. Empty means the default. */
export interface Details {
  title: string;
  author: string;
  /** Stored form: "1987-03-14", "2022-07", "2001" or "". */
  date: string;
  /** BCP 47; empty means the set's text language. */
  language: string;
  description: string;
  /** Separated by commas. */
  keywords: string;
  source: string;
}
/** The misspelled words among those asked about; `language` null: no spelling for the text's
 * language. */
export interface SpellingView { language: string | null; unknown: string[] }

export interface DetailsView { details: Details; defaultTitle: string; defaultLanguage: string }
/** Suggested details that would replace written ones: shown to use or dismiss. */
export interface SuggestedDetails {
  description: string;
  keywords: string[];
  author: string | null;
  date: string | null;
  language: string | null;
}
export interface DetailsSuggestion { details: Details; leftover: SuggestedDetails | null }
export type DatePrecision = "day" | "month" | "year" | "none";

export interface Point { x: number; y: number }
/** Four corners: top-left, top-right, bottom-right, bottom-left. */
export interface Quad { topLeft: Point; topRight: Point; bottomRight: Point; bottomLeft: Point }
export type AreaSource = "ai" | "detected" | "user";
export interface Area { id: string; quad: Quad; source: AreaSource; caption: string | null }
export type AreaAction = "add" | "change" | "fit" | "remove";

export type ScannerStatus =
  | { kind: "looking" }
  | { kind: "noScanner" }
  | { kind: "ready"; name: string }
  | { kind: "connecting"; name: string }
  | { kind: "scanning"; name: string; progress: number; set: SetId };

export interface ScannerChoice { id: string; name: string; selected: boolean }
export interface ScannerView { status: ScannerStatus; scanners: ScannerChoice[]; dpi: number; color: boolean }

export interface WaitingView {
  model: string;
  language: string;
  pages: number;
  size: number;
  downloading: number | null;
  /** Why the last download failed; retried with `downloadModel`. */
  failed: string | null;
}
export interface ReadingView { active: number; done: number; waiting: WaitingView[] }
export interface LanguageChoice {
  tag: string;
  model: string | null;
  /** It can be read; `size` is then what's left of its pack (its spelling part). */
  downloaded: boolean;
  size: number;
  /** The licence of its spelling dictionary, if its pack has one. */
  spelling: string | null;
}

export type ErrorCode =
  | "library" | "noSet" | "noPage" | "setExists" | "save" | "scannerBusy" | "noScanner"
  | "scannerDisconnected" | "scanFailed" | "readFailed" | "unsupportedLanguage"
  | "unsupportedScript" | "noDetectionModels" | "noDetectionLanguages" | "downloadFailed" | "imageFailed"
  | "aiNoKey" | "aiInvalidKey" | "aiForbidden" | "aiRateLimited" | "aiOverloaded" | "aiApi" | "aiConnection"
  | "aiPageChanged" | "aiRefused" | "aiTooLong" | "aiBadResponse" | "aiCancelled" | "aiKeyring" | "notCombined" | "noArea"
  | "spelling" | "exportFailed" | "importUnsupported";

export interface Rect { x: number; y: number; width: number; height: number }
/** Where a gap probably is on the page area: shares, origin top-left. */
export interface GapLocation { row: Rect; focus: { x: number; y: number }; approximate: boolean }

/** AI assist's key: whether one is saved. */
export interface AiKeyView { saved: boolean }

export interface AppError { code: ErrorCode; page: number | null; detail: string }

export type AppEvent =
  | { type: "library" }
  | { type: "set"; set: SetId }
  | { type: "page"; set: SetId; page: string }
  | { type: "document"; set: SetId }
  | { type: "improving"; set: SetId; page: string; chars: number }
  | { type: "scanned"; set: SetId; page: string; select: boolean }
  | ({ type: "scanner" } & ScannerView)
  | ({ type: "reading" } & ReadingView)
  | ({ type: "error" } & AppError);

/** What a set can be exported as, in the order they're listed. */
export type ExportFormat = "scansPdf" | "textPdf" | "markdown" | "website";
export type ExportWarning = { kind: "imageMissing" | "reading" | "cutOff"; page: number };
/** Where an export's folder goes: made, reused (empty or an earlier export), or numbered
 * because a folder of the title's name (`taken`) holds something else. */
export interface ExportFolder {
  path: string;
  /** Up to the folder, home as "~", ending in a separator. */
  parent: string;
  name: string;
  existing: "new" | "update" | "numbered";
  taken: string | null;
}

export interface ExportInfo {
  title: string;
  destination: string;
  formats: ExportFormat[];
  warnings: ExportWarning[];
  date: string;
  source: string;
}
/** The UI's words for what an export names and writes. */
export interface ExportWords { untitled: string; original: string; defaultCaption: string; date: string; source: string }

export function isAppError(e: unknown): e is AppError {
  return typeof e === "object" && e !== null && "code" in e && "detail" in e;
}

export const api = {
  sets: () => invoke<SetRow[]>("sets"),
  libraryRoot: () => invoke<string>("library_root"),
  languages: () => invoke<LanguageChoice[]>("languages"),
  lastLanguage: () => invoke<string>("last_language"),
  uiLanguage: () => invoke<string | null>("ui_language"),
  setUiLanguage: (language: string | null) => invoke<void>("set_ui_language", { language }),
  /** Settings > Appearance; setting it also gives the window's frame the same look. */
  appearance: () => invoke<Appearance>("appearance"),
  setAppearance: (appearance: Appearance) => invoke<void>("set_appearance", { appearance }),
  setMenus: (words: Record<string, string>) => invoke<void>("set_menus", { words }),
  split: () => invoke<number>("split"),
  setSplit: (split: number) => invoke<void>("set_split", { split }),
  createSet: (name: string, language: string, untitled: string) =>
    invoke<SetId>("create_set", { name, language, untitled }),
  renameSet: (set: SetId, name: string) => invoke<SetId>("rename_set", { set, name }),
  deleteSet: (set: SetId) => invoke<void>("delete_set", { set }),
  setLanguage: (set: SetId, language: string) => invoke<void>("set_language", { set, language }),
  openSet: (set: SetId) => invoke<SetView>("open_set", { set }),
  setView: (set: SetId) => invoke<SetView>("set_view", { set }),
  page: (set: SetId, page: string) => invoke<PageDetail>("page", { set, page }),
  readPage: (set: SetId, page: string) => invoke<void>("read_page", { set, page }),
  editPageText: (set: SetId, page: string, text: string) => invoke<void>("edit_page_text", { set, page, text }),
  flushDrafts: () => invoke<void>("flush_drafts"),
  setIssueDismissed: (set: SetId, page: string, issue: number, dismissed: boolean) =>
    invoke<void>("set_issue_dismissed", { set, page, issue, dismissed }),
  setPageRect: (set: SetId, page: string, rect: PageRect) => invoke<void>("set_page_rect", { set, page, rect }),
  resetPageRect: (set: SetId, page: string) => invoke<void>("reset_page_rect", { set, page }),
  rotatePage: (set: SetId, page: string, clockwise: boolean) => invoke<void>("rotate_page", { set, page, clockwise }),
  removePage: (set: SetId, page: string) => invoke<void>("remove_page", { set, page }),
  movePages: (set: SetId, from: number[], to: number) => invoke<void>("move_pages", { set, from, to }),
  reading: () => invoke<ReadingView>("reading"),
  downloadModel: (model: string) => invoke<void>("download_model", { model }),
  removeModel: (model: string) => invoke<void>("remove_model", { model }),
  scanner: () => invoke<ScannerView>("scanner"),
  setScanSettings: (dpi: number, color: boolean, scanner: string | null) =>
    invoke<void>("set_scan_settings", { dpi, color, scanner }),
  scan: (set: SetId, replace: string | null) => invoke<void>("scan", { set, replace }),
  cancelScan: () => invoke<void>("cancel_scan"),
  aiKey: () => invoke<AiKeyView>("ai_key"),
  saveAiKey: (key: string) => invoke<void>("save_ai_key", { key }),
  removeAiKey: () => invoke<void>("remove_ai_key"),
  testAiKey: (draft: string | null) => invoke<void>("test_ai_key", { draft }),
  improveWithAi: (set: SetId, page: string) => invoke<void>("improve_with_ai", { set, page }),
  improveAllWithAi: (set: SetId, again: boolean) => invoke<number>("improve_all_with_ai", { set, again }),
  stopImprovingAll: (set: SetId) => invoke<void>("stop_improving_all", { set }),
  locateGap: (set: SetId, page: string, text: string, line: number, column: number) =>
    invoke<GapLocation>("locate_gap", { set, page, text, line, column }),
  cancelAi: (set: SetId, page: string) => invoke<void>("cancel_ai", { set, page }),
  useAiText: (set: SetId, page: string) => invoke<void>("use_ai_text", { set, page }),
  setStage: (set: SetId, stage: SetStage) => invoke<void>("set_stage", { set, stage }),
  document: (set: SetId) => invoke<DocumentView>("document", { set }),
  editDocumentText: (set: SetId, text: string) => invoke<void>("edit_document_text", { set, text }),
  combineAgain: (set: SetId) => invoke<void>("combine_again", { set }),
  addToDocument: (set: SetId) => invoke<void>("add_to_document", { set }),
  removeFromDocument: (set: SetId) => invoke<void>("remove_from_document", { set }),
  reorderDocument: (set: SetId) => invoke<void>("reorder_document", { set }),
  setDocumentSection: (set: SetId, page: string, text: string) => invoke<void>("set_document_section", { set, page, text }),
  fillPageGaps: (set: SetId, page: string, text: string) => invoke<void>("fill_page_gaps", { set, page, text }),
  addFigure: (set: SetId, page: string, quad: Quad, tag: string | null, caption: string) =>
    invoke<string>("add_figure", { set, page, quad, tag, caption }),
  updateFigure: (set: SetId, page: string, id: string, quad: Quad) => invoke<void>("update_figure", { set, page, id, quad }),
  removeFigure: (set: SetId, page: string, id: string) => invoke<void>("remove_figure", { set, page, id }),
  fitFigure: (set: SetId, page: string, id: string) => invoke<boolean>("fit_figure", { set, page, id }),
  exportInfo: (set: SetId) => invoke<ExportInfo>("export_info", { set }),
  exportFolder: (set: SetId, destination: string, untitled: string) =>
    invoke<ExportFolder>("export_folder", { set, destination, untitled }),
  /** Writes the export and shows its folder; the folder's path. */
  exportSet: (set: SetId, formats: ExportFormat[], destination: string, words: ExportWords) =>
    invoke<string>("export", { set, formats, destination, words }),
  /** The folder picker; null when cancelled. */
  chooseFolder: (start: string, prompt: string) => invoke<string | null>("choose_folder", { start, prompt }),
  chooseImages: (prompt: string, kind: string) => invoke<string[]>("choose_images", { prompt, kind }),
  /** Adds image files as pages at index `at` (the end when null); returns the new pages. */
  importImages: (set: SetId, paths: string[], at: number | null) => invoke<string[]>("import_images", { set, paths, at }),
  details: (set: SetId) => invoke<DetailsView>("details", { set }),
  setDetails: (set: SetId, details: Details) => invoke<void>("set_details", { set, details }),
  suggestDetails: (set: SetId) => invoke<DetailsSuggestion>("suggest_details", { set }),
  cancelSuggestDetails: () => invoke<void>("cancel_suggest_details"),
  acceptDetailsSuggestion: (set: SetId, suggestion: SuggestedDetails) =>
    invoke<Details>("accept_details_suggestion", { set, suggestion }),
  dateFromTyped: (typed: string) => invoke<string | null>("date_from_typed", { typed }),
  dateWithPrecision: (stored: string, precision: DatePrecision) =>
    invoke<string>("date_with_precision", { stored, precision }),
  checkSpelling: (set: SetId, page: string | null, words: string[]) =>
    invoke<SpellingView>("check_spelling", { set, page, words }),
  spellingSuggestions: (set: SetId, page: string | null, word: string) =>
    invoke<string[]>("spelling_suggestions", { set, page, word }),
  learnWord: (set: SetId, page: string | null, word: string) => invoke<void>("learn_word", { set, page, word }),
  ignoreWord: (set: SetId, word: string) => invoke<void>("ignore_word", { set, word }),
  preview: (set: SetId, text: string) => invoke<string>("preview", { set, text }),
  scanPlaces: (set: SetId, text: string) => invoke<ScanPlace[]>("scan_places", { set, text }),
  undo: (set: SetId) => invoke<void>("undo", { set }),
  redo: (set: SetId) => invoke<void>("redo", { set }),
  /** Edit > Undo's and Redo's names. */
  nameUndo: (undo: string, redo: string) => invoke<void>("name_undo", { undo, redo }),
  openLink: (link: "console" | "billing" | "keys" | "website" | "license") => invoke<void>("open_link", { link }),
};

export function onEvent(handler: (e: AppEvent) => void): Promise<UnlistenFn> {
  return listen<AppEvent>("scanman", (e) => handler(e.payload));
}

// Images come through the `scanman:` scheme; WebKit on macOS reaches it as scanman://localhost.
const base = "scanman://localhost";

export function pageImageUrl(set: SetId, page: string, version: number): string {
  return `${base}/page/${encodeURIComponent(set)}/${page}?v=${version}`;
}

export function thumbnailUrl(set: SetId, page: string, version: number, rect: PageRect, size: number): string {
  // The rectangle is only there so a new one gets a new address.
  const r = [rect.x, rect.y, rect.width, rect.height, rect.angle].map((v) => v.toFixed(5)).join(",");
  return `${base}/thumb/${encodeURIComponent(set)}/${page}?size=${size}&v=${version}&r=${r}`;
}

export function figureUrl(set: SetId, figure: FigureRef, size: number): string {
  return `${base}/figure/${encodeURIComponent(set)}/${figure.page}/${encodeURIComponent(figure.id)}?size=${size}&v=${figure.version}&k=${figure.key}`;
}
