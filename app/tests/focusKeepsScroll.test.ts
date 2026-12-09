import { test } from "node:test";
import assert from "node:assert/strict";
import { focusKeepsScroll } from "../src/lib/focusKeepsScroll.ts";

/** An element that scrolls, inside `parent`. */
function box(parent: unknown = null) {
  return { parentElement: parent, scrollHeight: 1000, clientHeight: 100, scrollWidth: 100, clientWidth: 100, scrollTop: 0, scrollLeft: 0 };
}

test("focusing the text leaves it scrolled where it was", () => {
  const scroller = box();
  scroller.scrollTop = 300;
  const content = { ...box(scroller), scrollHeight: 100, ownerDocument: null } as unknown as HTMLElement;
  let given: FocusOptions | undefined;
  // WebKit 26 and later: preventScroll taken, but the caret's old place scrolled to anyway.
  content.focus = (options?: FocusOptions) => { given = options; scroller.scrollTop = 800; };
  focusKeepsScroll(content);
  content.focus({ preventScroll: true });
  assert.equal(scroller.scrollTop, 300);
  assert.deepEqual(given, { preventScroll: true });
});
