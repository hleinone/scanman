<script lang="ts">
  // A set's text language. Only downloaded language packs are offered, and "Detect
  // automatically", which chooses among them and needs at least two. A set whose pack was
  // removed shows its language disabled. The last item opens the language manager.
  import type { LanguageChoice } from "./api";
  import { languageName, locale, t } from "./i18n";

  let {
    languages,
    value,
    onchange,
    onmanage,
    id,
  }: { languages: LanguageChoice[]; value: string; onchange: (tag: string) => void; onmanage: () => void; id?: string } =
    $props();

  const MANAGE = "__manage";
  const downloaded = $derived(
    languages
      .filter((l) => l.tag !== "und" && l.downloaded)
      .sort((a, b) => languageName(a.tag).localeCompare(languageName(b.tag), locale())),
  );
  const missing = $derived(value !== "und" && !downloaded.some((l) => l.tag === value));

  function change(e: Event & { currentTarget: HTMLSelectElement }) {
    const chosen = e.currentTarget.value;
    // The set's language stays until the application says it changed.
    e.currentTarget.value = value;
    if (chosen === MANAGE) onmanage();
    else onchange(chosen);
  }
</script>

<select {id} {value} onchange={change}>
  <option value="und" disabled={downloaded.length < 2 && value !== "und"}>{t("language-detect")}</option>
  {#if missing && value}
    <option value={value} disabled>{t("language-missing", { language: languageName(value) })}</option>
  {/if}
  {#each downloaded as l (l.tag)}
    <option value={l.tag}>{languageName(l.tag)}</option>
  {/each}
  <option disabled>──────────</option>
  <option value={MANAGE}>{t("manage-languages")}</option>
</select>
