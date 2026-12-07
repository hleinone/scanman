// Bars that pack themselves, in steps: while a bar's full contents don't fit, it gets the
// class `tight` and what's only said is left out; if that's not enough, `brief` too, and its
// less important buttons show their icons instead of their names; then `compact`, and all of
// them do (the names stay in the tooltips). Measured, not set at fixed widths, since what a
// bar holds changes (a Fill Gaps count, Compare with AI…).

/** `floating`: the bar floats over its parent and must fit in it (its left inset on both
 * sides); else it must fit in itself. */
export function packed(node: HTMLElement, floating = false) {
  let frame = 0;
  const within = floating ? node.parentElement : null;
  const fits = () => within
    ? node.offsetLeft + node.scrollWidth + node.offsetLeft <= within.clientWidth
    : node.scrollWidth <= node.clientWidth + 1;
  const check = () => {
    cancelAnimationFrame(frame);
    frame = requestAnimationFrame(() => {
      node.classList.remove("tight", "brief", "compact");
      for (const step of ["tight", "brief", "compact"]) {
        if (fits()) return;
        node.classList.add(step);
      }
    });
  };
  const resized = new ResizeObserver(check);
  resized.observe(node);
  if (within) resized.observe(within);
  // New contents (another button, a longer name): measured again.
  const changed = new MutationObserver(check);
  changed.observe(node, { childList: true, subtree: true, characterData: true });
  check();
  return {
    destroy() {
      cancelAnimationFrame(frame);
      resized.disconnect();
      changed.disconnect();
    },
  };
}
