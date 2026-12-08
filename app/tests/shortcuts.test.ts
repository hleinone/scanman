// node --test tests/  (Node strips the types itself)
import { test } from "node:test";
import assert from "node:assert/strict";
import { modHeld, shortcut } from "../src/lib/shortcuts.ts";

test("a shortcut is written as a Mac's menus write it", () => {
  assert.equal(shortcut("Mod+J", true), "⌘J");
  assert.equal(shortcut("Mod+Shift+J", true), "⇧⌘J");
  assert.equal(shortcut("Mod+Alt+C", true), "⌥⌘C");
  assert.equal(shortcut("Mod+,", true), "⌘,");
});

test("elsewhere it is written with Ctrl, Alt and Shift", () => {
  assert.equal(shortcut("Mod+J", false), "Ctrl+J");
  assert.equal(shortcut("Mod+Shift+J", false), "Ctrl+Shift+J");
  assert.equal(shortcut("Mod+Alt+C", false), "Ctrl+Alt+C");
});

test("its key is ⌘ on a Mac and Ctrl elsewhere", () => {
  assert.equal(modHeld({ metaKey: true, ctrlKey: false }, true), true);
  assert.equal(modHeld({ metaKey: false, ctrlKey: true }, true), false);
  assert.equal(modHeld({ metaKey: false, ctrlKey: true }, false), true);
  assert.equal(modHeld({ metaKey: true, ctrlKey: false }, false), false);
});
