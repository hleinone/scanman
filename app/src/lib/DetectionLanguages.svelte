<script lang="ts">
  // The languages "Detect automatically" chooses among: the downloaded ones. Ticking one
  // downloads it, unticking removes it. Languages a set is read in are downloaded when a page
  // needs them, so they show up ticked here too.
  import type { LanguageChoice, ReadingView } from "./api";
  import { languageName, locale, megabytes, t } from "./i18n";

  let {
    languages,
    reading,
    ondownload,
    onremove,
    onclose,
  }: {
    languages: LanguageChoice[];
    reading: ReadingView | null;
    ondownload: (model: string) => void;
    onremove: (model: string) => void;
    onclose: () => void;
  } = $props();

  const offered = $derived(
    languages.filter((l) => l.model).sort((a, b) => languageName(a.tag).localeCompare(languageName(b.tag), locale)),
  );
  const state = (model: string | null) => reading?.waiting.find((w) => w.model === model);

  function toggle(l: LanguageChoice, on: boolean) {
    if (on) ondownload(l.model!);
    else onremove(l.model!);
  }

  let sheet: HTMLDivElement;
  $effect(() => sheet.querySelector<HTMLElement>("button.default")?.focus());
</script>

<div class="backdrop" role="presentation" onkeydown={(e) => (e.key === "Escape" || e.key === "Enter") && onclose()}>
  <div class="sheet" role="dialog" aria-modal="true" aria-label={t("detection-title")} bind:this={sheet}>
    <h2>{t("detection-title")}</h2>
    <p>{t("detection-help")}</p>
    <ul>
      {#each offered as l (l.tag)}
        {@const s = state(l.model)}
        {@const busy = s?.downloading != null}
        <li>
          <label>
            <input type="checkbox" checked={l.downloaded || busy} disabled={busy} onchange={(e) => toggle(l, e.currentTarget.checked)} />
            {languageName(l.tag)}
          </label>
          {#if busy}
            <span class="muted">{t("reading-downloading", { percent: Math.round(s!.downloading! * 100) })}</span>
          {:else if s?.failed}
            <span class="failed" title={s.failed}>{t("download-failed")}</span>
            <button onclick={() => ondownload(l.model!)}>{t("retry")}</button>
          {:else if !l.downloaded}
            <span class="muted">{megabytes(l.size)}</span>
          {/if}
        </li>
      {/each}
    </ul>
    <div class="buttons"><button class="primary default" onclick={onclose}>{t("done")}</button></div>
  </div>
</div>

<style>
  .backdrop { position: fixed; inset: 0; background: rgba(0, 0, 0, 0.2); display: flex; justify-content: center; align-items: flex-start; z-index: 110; }
  .sheet { margin-top: 70px; width: 420px; max-height: calc(100vh - 140px); display: flex; flex-direction: column; background: white; border-radius: 10px; padding: 18px 20px 16px; box-shadow: 0 12px 40px rgba(0, 0, 0, 0.3); }
  h2 { margin: 0 0 8px; font-size: 15px; }
  p { margin: 0 0 12px; color: var(--muted); line-height: 1.4; }
  ul { list-style: none; margin: 0; padding: 0; overflow: auto; display: grid; gap: 2px; }
  li { display: flex; align-items: center; gap: 8px; min-height: 26px; }
  label { flex: 1; display: flex; align-items: center; gap: 8px; }
  input { accent-color: var(--accent); margin: 0; }
  .failed { color: var(--error); }
  .buttons { display: flex; justify-content: flex-end; margin-top: 14px; }
</style>
