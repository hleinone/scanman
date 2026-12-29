<script lang="ts">
  import Icon from "./Icon.svelte";
  // The document sets, and below them how importing and reading are going, with the language models pages
  // wait for, and a new version when there is one. Click opens a set; ⌘-click and ⇧-click select more besides the one open, for
  // what's done to several at once from the context menu.
  import type { ImportingView, ReadingView, SetId, SetRow, UpdateView } from "./api";
  import { megabytes, t, tip } from "./i18n";
  import { shortcut } from "./shortcuts";
  import { modelName } from "./issues";

  let {
    sets,
    selected,
    extra = $bindable(),
    reading,
    importing,
    update,
    onupdate,
    onupdateclose,
    onselect,
    onnew,
    onimport,
    onmenu,
    ondownload,
  }: {
    sets: SetRow[];
    /** The set open. */
    selected: SetId | null;
    /** More sets selected, besides the one open. */
    extra: SetId[];
    reading: ReadingView | null;
    /** A PDF's pages being imported. */
    importing: ImportingView | null;
    /** A new version, found without asking. */
    update: UpdateView | null;
    onupdate: () => void;
    onupdateclose: () => void;
    onselect: (id: SetId) => void;
    onnew: () => void;
    /** Import Document…. */
    onimport: () => void;
    onmenu: (set: SetRow, x: number, y: number) => void;
    ondownload: (model: string) => void;
  } = $props();

  const total = $derived(reading ? reading.active + reading.done : 0);

  let anchor: SetId | null = null;
  /** The set open as this list last chose it: opened some other way (New Document, another
   * deleted), the anchor goes, as in the pages list. */
  let own: SetId | null = null;
  $effect(() => {
    if (selected !== own) { anchor = null; own = selected; }
  });

  /** In the selection: the set open or one more selected. */
  const chosen = (id: SetId) => id === selected || extra.includes(id);

  /** The context menu (or ⋯) of a set: one not selected is opened first, as in the pages list. */
  function menu(set: SetRow, x: number, y: number) {
    if (!chosen(set.id)) {
      extra = [];
      anchor = own = set.id;
      onselect(set.id);
    }
    onmenu(set, x, y);
  }

  function click(e: MouseEvent, set: SetRow) {
    if (e.metaKey && selected) {
      if (set.id === selected) return;
      extra = extra.includes(set.id) ? extra.filter((id) => id !== set.id) : [...extra, set.id];
      anchor = set.id;
    } else if (e.shiftKey && selected) {
      const from = anchor && sets.some((s) => s.id === anchor) ? anchor : selected;
      const a = sets.findIndex((s) => s.id === from), b = sets.findIndex((s) => s.id === set.id);
      const [lo, hi] = a < b ? [a, b] : [b, a];
      extra = sets.slice(lo, hi + 1).map((s) => s.id).filter((id) => id !== selected);
    } else {
      extra = [];
      anchor = own = set.id;
      onselect(set.id);
    }
  }
</script>

<aside>
  <header>
    <h1>{t("sets-title")}</h1>
    <button class="icon-button" onclick={onimport} title={tip(t("import-document"), undefined, t("import-document-help"))} aria-label={t("import-document")}><Icon name="import" /></button>
    <button class="icon-button" onclick={onnew} title={tip(t("set-new"), shortcut("Mod+N"), t("set-new-help"))} aria-label={t("set-new")}><Icon name="plus" /></button>
  </header>
  <nav>
    {#each sets as set (set.id)}
      <button class="set" class:selected={set.id === selected} class:chosen={extra.includes(set.id) && set.id !== selected}
        aria-pressed={chosen(set.id)} onclick={(e) => click(e, set)}
        oncontextmenu={(e) => { e.preventDefault(); menu(set, e.clientX, e.clientY); }}>
        <span class="name" title={set.name}>{set.name}</span>
        <span class="count">{set.pages}</span>
        <span class="more" role="presentation" title={t("set-more")}
          onclick={(e) => { e.stopPropagation(); const r = (e.currentTarget as HTMLElement).getBoundingClientRect(); menu(set, r.left, r.bottom + 2); }}>⋯</span>
      </button>
    {:else}
      <div class="empty">
        <p><strong>{t("no-sets")}</strong></p>
        <p class="muted">{t("no-sets-help")}</p>
        <button class="primary" onclick={onnew}>{t("set-new")}</button>
      </div>
    {/each}
  </nav>
  {#if importing || (reading && (reading.active > 0 || reading.waiting.length > 0))}
    <footer>
      {#if importing}
        <div class="progress">
          <span>{t("import-progress", { done: importing.done, total: importing.total })}</span>
          <div class="bar"><div style="width: {(100 * importing.done) / importing.total}%"></div></div>
        </div>
      {/if}
      {#if reading && reading.active > 0}
        <div class="progress">
          <span>{t("reading-progress", { done: reading.done, total })}</span>
          <div class="bar"><div style="width: {total ? (100 * reading.done) / total : 0}%"></div></div>
        </div>
      {/if}
      {#each reading?.waiting ?? [] as w (w.model)}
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
  {#if update}
    <footer>
      <div class="waiting" role="status">
        <span>{t("update-found-title", { app: "Scanman", version: update.version })}</span>
        <div class="buttons">
          <button class="primary" onclick={onupdate}>{t("update-open")}</button>
          <button onclick={onupdateclose}>{t("update-later")}</button>
        </div>
      </div>
    </footer>
  {/if}
</aside>

<style>
  aside { display: flex; flex-direction: column; height: 100%; background: var(--sidebar); border-right: 1px solid var(--line); }
  header { display: flex; align-items: center; gap: 4px; padding: 14px 10px 8px 16px; }
  h1 { flex: 1; min-width: 0; font-size: 11px; text-transform: uppercase; letter-spacing: 0.04em; color: var(--muted); margin: 0; font-weight: 600; }
  nav { flex: 1; overflow-y: auto; padding: 0 8px; }
  .set { display: flex; width: 100%; align-items: center; gap: 6px; border: none; background: transparent; border-radius: 6px; padding: 6px 8px; text-align: left; }
  /* Hovering doesn't hide whether a set is selected. */
  .set:hover:not(.selected, .chosen) { background: var(--hover-tint); }
  .set.selected { background: var(--accent); color: white; }
  .set.chosen { background: var(--accent-soft); }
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
  .buttons { display: flex; gap: 6px; flex-wrap: wrap; }
  .failed { color: var(--error); }
</style>
