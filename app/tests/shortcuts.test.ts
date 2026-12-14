// node --test tests/  (Node strips the types itself)
import { test } from "node:test";
import assert from "node:assert/strict";
import { menuKey, modHeld, shortcut } from "../src/lib/shortcuts.ts";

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

test("Windows and Linux: the menu bar's shortcuts by key, none on a Mac", () => {
  const press = (key: string, mods: { ctrl?: boolean; shift?: boolean; alt?: boolean } = {}) =>
    ({ key, ctrlKey: !!mods.ctrl, shiftKey: !!mods.shift, altKey: !!mods.alt, metaKey: false });
  assert.equal(menuKey(press("n", { ctrl: true }), false), "new-set");
  assert.equal(menuKey(press("S", { ctrl: true, shift: true }), false), "scan-page");
  assert.equal(menuKey(press("I", { ctrl: true, shift: true }), false), "import-images");
  assert.equal(menuKey(press(",", { ctrl: true }), false), "settings");
  assert.equal(menuKey(press("f", { ctrl: true }), false), "find");
  assert.equal(menuKey(press(";", { ctrl: true, shift: true }), false), "next-unknown-word", "; typed with Shift");
  assert.equal(menuKey(press("F11"), false), "full-screen");
  assert.equal(menuKey(press("s", { ctrl: true }), false), null);
  assert.equal(menuKey(press("n", { ctrl: true, alt: true }), false), null, "AltGr is Ctrl+Alt");
  assert.equal(menuKey(press("n"), false), null);
  assert.equal(menuKey(press("n", { ctrl: true }), true), null);
});
