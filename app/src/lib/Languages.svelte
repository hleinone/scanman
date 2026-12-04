<script lang="ts">
  // The text languages and their downloads: each language's text recognition model and its
  // data for detecting the language come down together. "Detect automatically" chooses among
  // the downloaded ones.
  import type { LanguageChoice, ReadingView } from "./api";
  import { languageName, locale, megabytes, t } from "./i18n";

  let { languages, reading, ondownload }: { languages: LanguageChoice[]; reading: ReadingView | null; ondownload: (model: string) => void } = $props();

  let open = $state(false);
  const offered = $derived(
    languages.filter((l) => l.tag !== "und").sort((a, b) => languageName(a.tag).localeCompare(languageName(b.tag), locale)),
  );

  function progress(model: string | null): number | null {
    return reading?.waiting.find((w) => w.model === model)?.downloading ?? null;
  }
</script>

<div class="languages">
  <button class="plain" aria-expanded={open} onclick={() => (open = !open)}>{t("languages-button")}</button>
  {#if open}
    <div class="cover" role="presentation" onpointerdown={() => (open = false)}></div>
    <div class="popover" role="dialog" aria-label={t("languages-title")} tabindex="-1" onkeydown={(e) => e.key === "Escape" && (open = false)}>
      <strong>{t("languages-title")}</strong>
      <p class="muted">{t("languages-help")}</p>
      <ul>
        {#each offered as l (l.tag)}
          {@const p = progress(l.model)}
          <li>
            <span class="name">{languageName(l.tag)}</span>
            {#if l.downloaded}
              <span class="done">✓ {t("language-downloaded")}</span>
            {:else if p !== null}
              <span class="muted">{t("reading-downloading", { percent: Math.round(p * 100) })}</span>
            {:else}
              <button onclick={() => l.model && ondownload(l.model)}>{t("language-download", { size: megabytes(l.size) })}</button>
            {/if}
          </li>
        {/each}
      </ul>
    </div>
  {/if}
</div>

<style>
  .languages { position: relative; }
  .cover { position: fixed; inset: 0; z-index: 40; }
  .popover { position: absolute; left: 0; top: calc(100% + 6px); z-index: 41; width: 320px; max-height: 70vh; overflow: auto; background: white; border: 1px solid var(--line); border-radius: 10px; padding: 12px 14px; box-shadow: 0 10px 30px rgba(0, 0, 0, 0.2); outline: none; }
  p { margin: 6px 0 10px; line-height: 1.4; }
  ul { list-style: none; margin: 0; padding: 0; display: grid; gap: 4px; }
  li { display: flex; align-items: center; justify-content: space-between; gap: 8px; min-height: 26px; }
  .done { color: var(--ok); }
</style>
