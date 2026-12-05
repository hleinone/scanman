// The UI's language: Fluent bundles for the system's preferred languages, with English
// always last, so a message missing from a translation shows in English.
import { FluentBundle, FluentResource, type FluentVariable } from "@fluent/bundle";
import en from "../../../locales/en.ftl?raw";
import fi from "../../../locales/fi.ftl?raw";

const sources: Record<string, string> = { en, fi };

function bundle(locale: string): FluentBundle {
  // Isolation marks would show up in plain text inputs and window titles.
  const b = new FluentBundle(locale, { useIsolating: false });
  const errors = b.addResource(new FluentResource(sources[locale]));
  for (const e of errors) console.error(`${locale}.ftl:`, e);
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

const locales = negotiate(navigator.languages ?? [navigator.language]);
const bundles = locales.map(bundle);

/** The UI's language, as a BCP 47 tag. */
export const locale = locales[0];

export function t(id: string, args?: Record<string, FluentVariable>): string {
  for (const b of bundles) {
    const message = b.getMessage(id);
    if (message?.value) return b.formatPattern(message.value, args);
  }
  console.warn("missing message", id);
  return id;
}

const languageNames = new Intl.DisplayNames([locale, "en"], { type: "language" });

/** A text language's name in the UI's language; `und` is "Detect automatically". */
export function languageName(tag: string): string {
  if (tag === "und") return t("language-detect");
  const name = languageNames.of(tag) ?? tag;
  return name.charAt(0).toLocaleUpperCase(locale) + name.slice(1);
}

/** A download size, in MB with the UI language's decimal separator. */
export function megabytes(bytes: number): string {
  const mb = bytes / 1_000_000;
  return `${mb.toLocaleString(locale, { maximumFractionDigits: mb < 10 ? 1 : 0 })} MB`;
}

/** An error from the Rust side in the UI's language (its detail may pick the wording). */
export function errorMessage(e: { code: string; detail: string }): string {
  return t(`error-${e.code.replace(/[A-Z]/g, (c) => "-" + c.toLowerCase())}`, { detail: e.detail });
}
