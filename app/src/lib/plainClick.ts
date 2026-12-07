// A plain click in the text places the cursor; only a real drag selects.
//
// CodeMirror starts a drag selection at the first movement of the pressed pointer, however
// small: a click whose pointer moves a pixel or two on its way (a trackpad's press often
// does) selects the characters between, and so does a click while the text moves under the
// pointer (as when the page shown changes with the click). Here a press selects only once the
// pointer has gone `DRAG` pixels from where it went down; until then the selection stays a
// cursor where the press began.

import { EditorSelection, EditorState, type Extension } from "@codemirror/state";
import { EditorView } from "@codemirror/view";

/** How far (in pixels) the pointer goes before a press is a drag. */
export const DRAG = 4;

/** The selection a press gives: `selection` as it is once dragged, else a cursor at where
 * each range began. */
export function pressed(selection: EditorSelection, dragged: boolean): EditorSelection {
  if (dragged || selection.ranges.every((r) => r.empty)) return selection;
  return EditorSelection.create(selection.ranges.map((r) => EditorSelection.cursor(r.anchor)), selection.mainIndex);
}

export function plainClicks(): Extension {
  // The press under way: where it went down, and whether it has gone far enough.
  let press: { x: number; y: number; dragged: boolean } | null = null;
  const moved = (e: MouseEvent) => {
    if (press && !press.dragged && Math.hypot(e.clientX - press.x, e.clientY - press.y) >= DRAG) press.dragged = true;
  };
  const up = () => {
    press = null;
    window.removeEventListener("mousemove", moved, true);
    window.removeEventListener("mouseup", up);
  };
  return [
    EditorView.domEventHandlers({
      mousedown: (e) => {
        // Shift extends, and a double or triple click selects a word or a line, as ever.
        if (e.button !== 0 || e.shiftKey || e.detail > 1) return false;
        press = { x: e.clientX, y: e.clientY, dragged: false };
        window.addEventListener("mousemove", moved, true);
        // On the window, after CodeMirror's own on the document.
        window.addEventListener("mouseup", up);
        return false;
      },
    }),
    EditorState.transactionFilter.of((tr) => {
      if (!press || press.dragged || !tr.selection || !tr.isUserEvent("select.pointer")) return tr;
      const selection = pressed(tr.selection, false);
      return selection === tr.selection ? tr : [tr, { selection, userEvent: "select.pointer", sequential: true }];
    }),
  ];
}
