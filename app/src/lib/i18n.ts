// The UI's language: Fluent bundles for the language chosen in Settings, or else the system's
// preferred languages, with English always last, so a message missing from a translation
// shows in English. Changing it (`useLanguage`) changes the text everywhere at once.
import { FluentBundle, FluentResource, type FluentVariable } from "@fluent/bundle";
import de from "../../../locales/de.ftl?raw";
import en from "../../../locales/en.ftl?raw";
import es from "../../../locales/es.ftl?raw";
import fi from "../../../locales/fi.ftl?raw";
import fr from "../../../locales/fr.ftl?raw";
import sv from "../../../locales/sv.ftl?raw";
import deWindows from "../../../locales/windows/de.ftl?raw";
import enWindows from "../../../locales/windows/en.ftl?raw";
import esWindows from "../../../locales/windows/es.ftl?raw";
import fiWindows from "../../../locales/windows/fi.ftl?raw";
import frWindows from "../../../locales/windows/fr.ftl?raw";
import svWindows from "../../../locales/windows/sv.ftl?raw";
import { ui } from "./uiLanguage.svelte";
import { shortcut } from "./shortcuts";

// In the order of their own names: Deutsch, English, Español, Français, Suomi, Svenska.
const sources: Record<string, string> = { de, en, es, fr, fi, sv };

/** On Windows, its own words where they differ from the Mac's (Recycle Bin, Credential
 *  Manager, Enter, the menus' names), read on top of each language's. */
const windows: Record<string, string> = {
  de: deWindows, en: enWindows, es: esWindows, fr: frWindows, fi: fiWindows, sv: svWindows,
};
const onWindows = typeof navigator !== "undefined" && /Windows/.test(navigator.userAgent);

/** The languages the UI can be in, by tag. */
export const UI_LANGUAGES = Object.keys(sources);

const bundles = new Map<string, FluentBundle>();
function bundle(locale: string): FluentBundle {
  let b = bundles.get(locale);
  if (!b) {
    // Isolation marks would show up in plain text inputs and window titles.
    b = new FluentBundle(locale, { useIsolating: false });
    const errors = b.addResource(new FluentResource(sources[locale]));
    for (const e of errors) console.error(`${locale}.ftl:`, e);
    if (onWindows) {
      const overrides = b.addResource(new FluentResource(windows[locale]), { allowOverrides: true });
      for (const e of overrides) console.error(`windows/${locale}.ftl:`, e);
    }
    bundles.set(locale, b);
  }
  return b;
}

/** The supported languages in the user's order of preference, English last. */
export function negotiate(preferred: readonly string[]): string[] {
  const chosen: string[] = [];
  for (const tag of preferred) {
    const base = tag.toLowerCase().split("-")[0];
    if (base in sources && !chosen.includes(base)) chosen.push(base);
  }
  if (!chosen.includes("en")) chosen.push("en");
  return chosen;
}

/** Shows the UI in `language` ("en", "fi", …), or with none in the system's. */
export function useLanguage(language: string | null) {
  ui.locales = negotiate(language ? [language] : (navigator.languages ?? [navigator.language]));
  document.documentElement.lang = ui.locales[0];
}
useLanguage(null);

/** The UI's language, as a BCP 47 tag. */
export function locale(): string {
  return ui.locales[0];
}

/** A button's tooltip: its name and shortcut ("Find & Replace (⌘F)") on the first line, then
 *  what it does or why it can't, a line each. */
export function tip(title: string, keys?: string, ...hints: (string | undefined)[]): string {
  return [keys ? `${title} (${keys})` : title, ...hints.filter((h) => h)].join("\n");
}

export function t(id: string, args?: Record<string, FluentVariable>): string {
  for (const l of ui.locales) {
    const b = bundle(l);
    const message = b.getMessage(id);
    if (message?.value) return b.formatPattern(message.value, args);
  }
  console.warn("missing message", id);
  return id;
}

/** A language's name in its own language ("Suomi"), for choosing the UI's. */
export function ownName(tag: string): string {
  const name = new Intl.DisplayNames([tag], { type: "language" }).of(tag) ?? tag;
  return name.charAt(0).toLocaleUpperCase(tag) + name.slice(1);
}

const languageNames = new Map<string, Intl.DisplayNames>();

/** A text language's name in the UI's language; `und` is "Detect automatically". */
export function languageName(tag: string): string {
  if (tag === "und") return t("language-detect");
  const l = locale();
  let names = languageNames.get(l);
  if (!names) languageNames.set(l, (names = new Intl.DisplayNames([l, "en"], { type: "language" })));
  let name = tag;
  try { name = names.of(tag) ?? tag; } catch { /* not a language tag */ }
  return name.charAt(0).toLocaleUpperCase(l) + name.slice(1);
}

/** A download size, in MB with the UI language's decimal separator. */
export function megabytes(bytes: number): string {
  const mb = bytes / 1_000_000;
  return `${mb.toLocaleString(locale(), { maximumFractionDigits: mb < 10 ? 1 : 0 })} MB`;
}

/** An error from the Rust side in the UI's language (its detail may pick the wording). */
export function errorMessage(e: { code: string; detail: string }): string {
  return t(`error-${e.code.replace(/[A-Z]/g, (c) => "-" + c.toLowerCase())}`, { detail: e.detail, settings: shortcut("Mod+,") });
}
