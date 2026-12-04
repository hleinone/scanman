<script lang="ts">
  // A text language: "Detect automatically" first, then the languages by name. Ones not
  // downloaded show their download size. Detecting chooses among the downloaded languages,
  // so it can't be picked before one is downloaded.
  import type { LanguageChoice } from "./api";
  import { languageName, megabytes, locale, t } from "./i18n";

  let { languages, value, onchange, id }: { languages: LanguageChoice[]; value: string; onchange: (tag: string) => void; id?: string } = $props();

  const sorted = $derived([
    ...languages.filter((l) => l.tag === "und"),
    ...languages.filter((l) => l.tag !== "und").sort((a, b) => languageName(a.tag).localeCompare(languageName(b.tag), locale)),
  ]);
  const canDetect = $derived(languages.some((l) => l.tag !== "und" && l.downloaded));

  function label(l: LanguageChoice): string {
    if (l.tag === "und") return canDetect ? t("language-detect") : t("language-detect-unavailable");
    return languageName(l.tag) + (l.downloaded ? "" : ` (${t("language-not-downloaded", { size: megabytes(l.size) })})`);
  }
</script>

<select {id} {value} onchange={(e) => onchange(e.currentTarget.value)}>
  {#each sorted as l (l.tag)}
    <option value={l.tag} disabled={l.tag === "und" && !canDetect && value !== "und"}>{label(l)}</option>
  {/each}
</select>
