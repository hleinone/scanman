// Keyboard shortcuts as each platform writes them, and the key a shortcut is pressed with:
// ⌘ on a Mac, Ctrl on Windows and Linux (as the menu bar's CmdOrCtrl).

export const onMac = typeof navigator !== "undefined" && /Mac|iPhone|iPad/.test(navigator.userAgent);

/** A shortcut such as "Mod+Shift+J" ("Mod" is ⌘ or Ctrl) as this platform's menus write it:
 *  ⇧⌘J on a Mac, Ctrl+Shift+J elsewhere. */
export function shortcut(spec: string, mac = onMac): string {
  const parts = spec.split("+");
  const key = parts.pop() ?? "";
  const has = (m: string) => parts.includes(m);
  if (mac) return (has("Ctrl") ? "⌃" : "") + (has("Alt") ? "⌥" : "") + (has("Shift") ? "⇧" : "") + (has("Mod") ? "⌘" : "") + key;
  return [has("Mod") || has("Ctrl") ? "Ctrl" : "", has("Alt") ? "Alt" : "", has("Shift") ? "Shift" : "", key].filter((p) => p).join("+");
}

/** Whether a shortcut's key is held: ⌘ on a Mac, Ctrl elsewhere. */
export function modHeld(e: { metaKey: boolean; ctrlKey: boolean }, mac = onMac): boolean {
  return mac ? e.metaKey : e.ctrlKey;
}

/** The menu item a key press stands for on Windows and Linux, where the menu bar's shortcuts
 *  don't reach it while the page has the keyboard (WebView2 keeps the keys); none on a Mac,
 *  where the menu bar takes them first. Undo and Redo are left to the texts and the undo
 *  handling. */
export function menuKey(
  e: { key: string; ctrlKey: boolean; shiftKey: boolean; altKey: boolean; metaKey: boolean },
  mac = onMac,
): string | null {
  if (mac || e.altKey || e.metaKey) return null;
  if (e.key === "F11") return e.ctrlKey || e.shiftKey ? null : "full-screen";
  if (!e.ctrlKey) return null;
  const key = e.key.toLowerCase();
  // ";" is typed with Shift on many keyboards (Finnish, Swedish, German), so Shift is ignored.
  if (key === ";") return "next-unknown-word";
  if (e.shiftKey) return key === "s" ? "scan-page" : key === "i" ? "import-images" : null;
  return ({ n: "new-set", ",": "settings", f: "find" } as Record<string, string>)[key] ?? null;
}
