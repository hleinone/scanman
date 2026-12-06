// While a drag is on, nothing else in the window reacts to the pointer: no text gets
// selected in the other pane, and the drag's cursor stays wherever the pointer goes.

let on = false;

/** Starts (or updates the cursor of) the drag. */
export function holdPointer(cursor: string) {
  const root = document.documentElement;
  root.classList.add("dragging");
  root.style.setProperty("--drag-cursor", cursor || "default");
  if (!on) {
    on = true;
    // A selection that had started already goes.
    window.getSelection()?.removeAllRanges();
  }
}

/** Ends the drag. */
export function releasePointer() {
  on = false;
  const root = document.documentElement;
  root.classList.remove("dragging");
  root.style.removeProperty("--drag-cursor");
}
