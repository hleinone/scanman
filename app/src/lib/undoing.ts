// Edit > Undo and Redo (⌘Z, ⇧⌘Z), by where the focus is: a text field's own undo, then the
// text editor's typing, then the application's own changes (image areas, page breaks), which
// the backend keeps by set; an application change made after the typing goes first.
import { redo, redoDepth, undo, undoDepth } from "@codemirror/commands";
import { Transaction } from "@codemirror/state";
import { EditorView } from "@codemirror/view";

/** The application's changes: undo or redo the last one, if there's one. */
export interface AppHistory {
  undo(): void;
  redo(): void;
}

let app: AppHistory | null = null;

/** Where the application's changes go (the window registers them). */
export function setAppHistory(history: AppHistory | null) { app = history; }

/** A field of its own (an input, a textarea, Find's fields): undoes its own typing. */
export function isField(el: Element | null): boolean {
  if (!el) return false;
  if (el instanceof HTMLTextAreaElement) return !el.readOnly;
  if (el instanceof HTMLInputElement) return !el.readOnly && !["checkbox", "radio", "button", "submit", "range", "color", "file"].includes(el.type);
  return false;
}

/** The text editor `el` is in, if any. */
export function editorOf(el: Element | null): EditorView | null {
  const dom = el?.closest?.(".cm-editor");
  return dom instanceof HTMLElement ? EditorView.findFromDOM(dom) : null;
}

/** When the application last made a change in the UI's hands (a page break set, an image
 * area drawn), and when each editor was last typed in: Undo takes back the later. */
let appChangedAt = 0;
const typedAt = new WeakMap<EditorView, number>();

/** The application made a change the user asked for: Undo takes it back before older typing. */
export function noteAppChange() { appChangedAt = performance.now(); }

/** Keeps when the editor was typed in (what its own Undo would take back). */
export const typingClock = EditorView.updateListener.of((u) => {
  if (u.transactions.some((tr) => tr.docChanged && tr.annotation(Transaction.addToHistory) !== false)) typedAt.set(u.view, performance.now());
});

/** Undo in `view` goes to the application's change first: it came after the typing. */
function appFirst(view: EditorView): boolean {
  return appChangedAt > (typedAt.get(view) ?? 0);
}

/** When ⌘Z last did something: the menu's own ⌘Z right after it is the same key press. */
let lastKey = 0;

/** ⌘Z (or ⇧⌘Z, `forward`) in the text editor `view`: its typing, then the application's. */
export function keyUndo(view: EditorView, forward: boolean): boolean {
  lastKey = performance.now();
  if (!forward && appFirst(view)) {
    appChangedAt = 0;
    app?.undo();
    return true;
  }
  if (!(forward ? redo(view) : undo(view))) {
    if (forward) app?.redo(); else app?.undo();
  }
  return true;
}

/** ⌘Z with the focus outside any text: the application's change. */
export function keyAppUndo(forward: boolean) {
  lastKey = performance.now();
  if (forward) app?.redo(); else app?.undo();
}

/** Edit > Undo or Redo (`forward`) chosen: done where the focus is. */
export function menuUndo(forward: boolean) {
  if (performance.now() - lastKey < 300) return;
  const el = document.activeElement;
  if (isField(el)) {
    document.execCommand(forward ? "redo" : "undo");
    return;
  }
  const view = editorOf(el);
  if (view && !forward && appFirst(view)) { appChangedAt = 0; app?.undo(); return; }
  if (view && (forward ? redo(view) : undo(view))) return;
  if (forward) app?.redo(); else app?.undo();
}

/** What Undo and Redo would do where the focus is: the text's own ("own"), or the
 * application's change. */
export function undoTarget(): { undo: "own" | "app"; redo: "own" | "app" } {
  const el = document.activeElement;
  if (isField(el)) return { undo: "own", redo: "own" };
  const view = editorOf(el);
  return {
    undo: view && undoDepth(view.state) > 0 && !appFirst(view) ? "own" : "app",
    redo: view && redoDepth(view.state) > 0 ? "own" : "app",
  };
}
