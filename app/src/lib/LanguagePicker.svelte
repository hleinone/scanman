<script lang="ts">
  // A text language: "Detect automatically" first, then the languages by name. Ones not
  // downloaded show their download size.
  import type { LanguageChoice } from "./api";
  import { languageName, megabytes, locale, t } from "./i18n";

  let { languages, value, onchange, id }: { languages: LanguageChoice[]; value: string; onchange: (tag: string) => void; id?: string } = $props();

  const sorted = $derived([
    ...languages.filter((l) => l.tag === "und"),
    ...languages.filter((l) => l.tag !== "und").sort((a, b) => languageName(a.tag).localeCompare(languageName(b.tag), locale)),
  ]);
</script>

<select {id} {value} onchange={(e) => onchange(e.currentTarget.value)}>
  {#each sorted as l (l.tag)}
    <option value={l.tag}>
      {languageName(l.tag)}{l.downloaded ? "" : ` (${t("language-not-downloaded", { size: megabytes(l.size) })})`}
    </option>
  {/each}
</select>
