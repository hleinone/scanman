<script lang="ts">
  // A set's text language: "Detect automatically" first, then the languages by name. Missing
  // languages are downloaded when a page needs them, so the list doesn't show what's
  // downloaded. Its last item opens the languages automatic detection chooses among.
  import type { LanguageChoice } from "./api";
  import { languageName, locale, t } from "./i18n";

  let {
    languages,
    value,
    onchange,
    ondetection,
    id,
  }: { languages: LanguageChoice[]; value: string; onchange: (tag: string) => boolean; ondetection: () => void; id?: string } =
    $props();

  const DETECTION = "__detection";
  const sorted = $derived([
    ...languages.filter((l) => l.tag === "und"),
    ...languages.filter((l) => l.tag !== "und").sort((a, b) => languageName(a.tag).localeCompare(languageName(b.tag), locale)),
  ]);

  function change(e: Event & { currentTarget: HTMLSelectElement }) {
    const chosen = e.currentTarget.value;
    if (chosen === DETECTION) {
      e.currentTarget.value = value;
      ondetection();
    } else if (!onchange(chosen)) {
      // Not chosen (yet): show the language the set has.
      e.currentTarget.value = value;
    }
  }
</script>

<select {id} {value} onchange={change}>
  {#each sorted as l (l.tag)}
    <option value={l.tag}>{languageName(l.tag)}</option>
  {/each}
  <option disabled>──────────</option>
  <option value={DETECTION}>{t("detection-languages")}</option>
</select>
