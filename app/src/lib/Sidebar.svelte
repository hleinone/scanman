<script lang="ts">
  import Icon from "./Icon.svelte";
  // The document sets, and below them how reading is going, with the language models pages
  // wait for.
  import type { ReadingView, SetId, SetRow } from "./api";
  import { megabytes, t, tip } from "./i18n";
  import { modelName } from "./issues";

  let {
    sets,
    selected,
    reading,
    onselect,
    onnew,
    onmenu,
    ondownload,
  }: {
    sets: SetRow[];
    selected: SetId | null;
    reading: ReadingView | null;
    onselect: (id: SetId) => void;
    onnew: () => void;
    onmenu: (set: SetRow, x: number, y: number) => void;
    ondownload: (model: string) => void;
  } = $props();

  const total = $derived(reading ? reading.active + reading.done : 0);
</script>

<aside>
  <header>
    <h1>{t("sets-title")}</h1>
    <button class="plain add" onclick={onnew} title={tip(t("set-new"), "⌘N", t("set-new-help"))} aria-label={t("set-new")}><Icon name="plus" /></button>
  </header>
  <nav>
    {#each sets as set (set.id)}
      <button class="set" class:selected={set.id === selected} onclick={() => onselect(set.id)}
        oncontextmenu={(e) => { e.preventDefault(); onmenu(set, e.clientX, e.clientY); }}>
        <span class="name">{set.name}</span>
        <span class="count">{set.pages}</span>
        <span class="more" role="presentation" title={t("set-rename") + " / " + t("set-delete")}
          onclick={(e) => { e.stopPropagation(); const r = (e.currentTarget as HTMLElement).getBoundingClientRect(); onmenu(set, r.left, r.bottom + 2); }}>⋯</span>
      </button>
    {:else}
      <div class="empty">
        <p><strong>{t("no-sets")}</strong></p>
        <p class="muted">{t("no-sets-help")}</p>
        <button class="primary" onclick={onnew}>{t("set-new")}</button>
      </div>
    {/each}
  </nav>
  {#if reading && (reading.active > 0 || reading.waiting.length > 0)}
    <footer>
      {#if reading.active > 0}
        <div class="progress">
          <span>{t("reading-progress", { done: reading.done, total })}</span>
          <div class="bar"><div style="width: {total ? (100 * reading.done) / total : 0}%"></div></div>
        </div>
      {/if}
      {#each reading.waiting as w (w.model)}
        <div class="waiting">
          {#if w.downloading !== null}
            <span>{t("reading-downloading-language", { language: modelName(w.model), percent: Math.round(w.downloading * 100) })}</span>
            <div class="bar"><div style="width: {w.downloading * 100}%"></div></div>
          {:else if w.failed}
            <span class="failed" title={w.failed}>{t("reading-download-failed", { language: modelName(w.model) })}</span>
            <button class="primary" onclick={() => ondownload(w.model)}>{t("retry")}</button>
          {:else}
            <span>{t("reading-pack-missing", { language: modelName(w.model) })}</span>
            <button class="primary" onclick={() => ondownload(w.model)}>{t("reading-download", { size: megabytes(w.size) })}</button>
          {/if}
          {#if w.pages}<span class="muted">{t("reading-waiting", { pages: w.pages })}</span>{/if}
        </div>
      {/each}
    </footer>
  {/if}
</aside>

<style>
  aside { display: flex; flex-direction: column; height: 100%; background: var(--sidebar); border-right: 1px solid var(--line); }
  header { display: flex; align-items: center; justify-content: space-between; padding: 14px 10px 8px 16px; }
  h1 { font-size: 11px; text-transform: uppercase; letter-spacing: 0.04em; color: var(--muted); margin: 0; font-weight: 600; }
  .add { font-size: 16px; line-height: 1; color: var(--accent-text); }
  nav { flex: 1; overflow-y: auto; padding: 0 8px; }
  .set { display: flex; width: 100%; align-items: center; gap: 6px; border: none; background: transparent; border-radius: 6px; padding: 6px 8px; text-align: left; }
  .set:hover:not(.selected) { background: var(--hover-tint); }
  .set.selected { background: var(--accent); color: white; }
  .name { flex: 1; overflow: hidden; text-overflow: ellipsis; }
  .count { color: var(--muted); font-variant-numeric: tabular-nums; font-size: 12px; }
  .selected .count { color: rgba(255, 255, 255, 0.8); }
  .more { opacity: 0; padding: 0 4px; border-radius: 4px; }
  .set:hover .more, .set.selected .more { opacity: 0.8; }
  .more:hover { background: var(--hover-tint); }
  .empty { padding: 12px 8px; line-height: 1.4; }
  .empty p { margin: 0 0 8px; }
  footer { border-top: 1px solid var(--line); padding: 10px 14px 12px; display: grid; gap: 10px; }
  .progress, .waiting { display: grid; gap: 5px; line-height: 1.35; }
  .waiting button { justify-self: start; }
  .failed { color: var(--error); }
</style>
