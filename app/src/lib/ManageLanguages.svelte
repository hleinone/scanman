<script lang="ts">
  // Language packs: every language Scanman reads, with what's downloaded. Several can be
  // ticked and downloaded at once; each downloaded one can be removed. A pack holds what's
  // needed to read the language, to recognize it, and to check its spelling (whose licence is
  // named under it). A pack that can be read but misses its spelling part offers that.
  import type { LanguageChoice, ReadingView } from "./api";
  import { languageName, locale, megabytes, t } from "./i18n";
  import { licenceWords } from "./licence";

  let {
    languages,
    reading,
    preselect = [],
    ondownload,
    onremove,
    oncancel,
    onclose,
  }: {
    languages: LanguageChoice[];
    reading: ReadingView | null;
    preselect?: string[];
    ondownload: (models: string[]) => void;
    onremove: (model: string) => void;
    oncancel: (model: string) => void;
    onclose: () => void;
  } = $props();

  const offered = $derived(
    languages.filter((l) => l.model).sort((a, b) => languageName(a.tag).localeCompare(languageName(b.tag), locale())),
  );
  const progress = (model: string | null) => reading?.waiting.find((w) => w.model === model);
  // svelte-ignore state_referenced_locally
  let ticked = $state<string[]>(preselect);
  const available = (l: LanguageChoice) => !l.downloaded && progress(l.model)?.downloading == null;
  const chosen = $derived(offered.filter((l) => ticked.includes(l.tag) && available(l)));
  const total = $derived(chosen.reduce((sum, l) => sum + l.size, 0));

  function download() {
    ondownload(chosen.map((l) => l.model!));
    ticked = [];
  }

  let sheet: HTMLDivElement;
  $effect(() => sheet.querySelector<HTMLElement>("button.default:not(:disabled), button.close")?.focus());
</script>

<div class="backdrop" role="presentation" onkeydown={(e) => e.key === "Escape" && onclose()}>
  <div class="sheet" role="dialog" aria-modal="true" aria-label={t("languages-title")} bind:this={sheet}>
    <h2>{t("languages-title")}</h2>
    <p>{t("languages-help")}</p>
    <ul>
      {#each offered as l (l.tag)}
        {@const p = progress(l.model)}
        <li>
          <label>
            <input type="checkbox" disabled={!available(l)} checked={l.downloaded || p?.downloading != null || ticked.includes(l.tag)}
              onchange={(e) => (ticked = e.currentTarget.checked ? [...ticked, l.tag] : ticked.filter((x) => x !== l.tag))} />
            <span class="name">
              {languageName(l.tag)}
              {#if l.spelling}<span class="licence">{t("language-spelling", { licence: licenceWords(l.spelling, { and: t("licence-and"), or: t("licence-or") }) })}</span>{/if}
            </span>
          </label>
          {#if p?.downloading != null}
            <span class="muted">{t("reading-downloading", { percent: Math.round(p.downloading * 100) })}</span>
            <button class="plain" onclick={() => oncancel(l.model!)}>{t("cancel")}</button>
          {:else if l.downloaded && l.size > 0 && !p?.failed}
            <span class="muted">{t("language-spelling-missing")}</span>
            <button onclick={() => ondownload([l.model!])}>{t("reading-download", { size: megabytes(l.size) })}</button>
          {:else if l.downloaded && !p?.failed}
            <span class="done">✓ {t("language-downloaded")}</span>
            <button class="plain remove" onclick={() => onremove(l.model!)}>{t("remove")}</button>
          {:else if p?.failed}
            <span class="failed" title={p.failed}>{t("download-failed")}</span>
            <button onclick={() => ondownload([l.model!])}>{t("retry")}</button>
          {:else}
            <span class="muted">{megabytes(l.size)}</span>
          {/if}
        </li>
      {/each}
    </ul>
    <p class="note">{t("languages-spelling-help")}</p>
    <div class="buttons">
      <button class="close" onclick={onclose}>{t("close")}</button>
      <button class="primary default" disabled={!chosen.length} onclick={download}>
        {chosen.length ? t("languages-download", { count: chosen.length, size: megabytes(total) }) : t("languages-download-none")}
      </button>
    </div>
  </div>
</div>

<style>
  .backdrop { position: fixed; inset: 0; background: var(--backdrop); display: flex; justify-content: center; align-items: flex-start; z-index: 110; }
  .sheet { margin-top: 60px; width: 460px; max-height: calc(100vh - 120px); display: flex; flex-direction: column; background: var(--surface); border-radius: 10px; padding: 18px 20px 16px; box-shadow: 0 12px 40px var(--shadow); }
  h2 { margin: 0 0 8px; font-size: 15px; }
  p { margin: 0 0 12px; color: var(--muted); line-height: 1.4; }
  ul { list-style: none; margin: 0; padding: 0; overflow: auto; display: grid; gap: 2px; }
  li { display: flex; align-items: center; gap: 8px; min-height: 28px; }
  label { flex: 1; display: flex; align-items: center; gap: 8px; }
  .name { display: flex; flex-direction: column; }
  .licence { font-size: 11px; color: var(--muted); }
  .note { margin: 10px 0 0; font-size: 12px; }
  input { accent-color: var(--accent); margin: 0; }
  .done { color: var(--ok); }
  .remove { color: var(--error); }
  .failed { color: var(--error); }
  .buttons { display: flex; justify-content: flex-end; gap: 8px; margin-top: 14px; }
</style>
