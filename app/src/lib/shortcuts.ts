// Keyboard shortcuts as each platform writes them, and the key a shortcut is pressed with:
// ⌘ on a Mac, Ctrl on Windows and Linux (as the menu bar's CmdOrCtrl).

const onMac = typeof navigator !== "undefined" && /Mac|iPhone|iPad/.test(navigator.userAgent);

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
