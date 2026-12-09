// Focusing the text never scrolls it.
//
// CodeMirror focuses its text with `focus({ preventScroll: true })` (on a click while the text
// isn't focused, as when the Find field is, and in `view.focus()`). WebKit 26 and later take the
// option but scroll anyway, to where the caret last was: a click to place the cursor jumped to
// the previous cursor or the current find match. CodeMirror works around this only in Safari
// itself, found by "Version/" in the user agent, which the application's webview doesn't have.
// Here every focus of the text puts the scroll positions around it back as they were.

/** Makes focusing `dom` leave the scroll positions of it and everything around it as they were. */
export function focusKeepsScroll(dom: HTMLElement): void {
  const focus = dom.focus;
  dom.focus = function (options?: FocusOptions) {
    const stack: { el: Element; top: number; left: number }[] = [];
    for (let el: Element | null = dom; el; el = el.parentElement) {
      if (el.scrollHeight > el.clientHeight || el.scrollWidth > el.clientWidth) stack.push({ el, top: el.scrollTop, left: el.scrollLeft });
    }
    const root = dom.ownerDocument?.scrollingElement ?? null;
    const page = root ? { top: root.scrollTop, left: root.scrollLeft } : null;
    focus.call(this, options);
    for (const s of stack) {
      if (s.el.scrollTop !== s.top) s.el.scrollTop = s.top;
      if (s.el.scrollLeft !== s.left) s.el.scrollLeft = s.left;
    }
    if (root && page && (root.scrollTop !== page.top || root.scrollLeft !== page.left)) {
      root.scrollTop = page.top;
      root.scrollLeft = page.left;
    }
  };
}
