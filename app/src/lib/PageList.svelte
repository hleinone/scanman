<script lang="ts">
  // The set's pages as thumbnails with their number and status. Click selects, ⌘-click and
  // ⇧-click select more, dragging moves the selected pages, arrow keys move the selection,
  // and the context menu has the page's actions. Between two pages a link shows where the
  // paragraph continues from one onto the next.
  import type { PageRow, SetId } from "./api";
  import { thumbnailUrl } from "./api";
  import { t } from "./i18n";
  import { shortcut } from "./shortcuts";
  import { statusText } from "./issues";
  import StatusIcon from "./StatusIcon.svelte";
  import Icon from "./Icon.svelte";

  let {
    set,
    pages,
    selected = $bindable(),
    extra = $bindable(),
    onmove,
    onmenu,
    fileDropAt = null,
  }: {
    set: SetId;
    pages: PageRow[];
    /** The page shown. */
    selected: string | null;
    /** More pages selected for moving, besides `selected`. */
    extra: string[];
    onmove: (from: number[], to: number) => void;
    onmenu: (page: PageRow, x: number, y: number) => void;
    /** Where image files being dragged over the list would go. */
    fileDropAt?: number | null;
  } = $props();


  let list: HTMLDivElement;
  let anchor: string | null = null;
  /** The page shown as this list last chose it: chosen some other way, the anchor goes. */
  let own: string | null = null;
  $effect(() => {
    if (selected !== own) { anchor = null; own = selected; }
  });

  const chosen = $derived(new Set([...(selected ? [selected] : []), ...extra]));

  // As in the documents list: ⌘- and ⇧-click change only what's selected; the page shown stays.
  function click(e: MouseEvent, page: PageRow) {
    if (e.metaKey && selected) {
      if (page.id === selected) return;
      extra = chosen.has(page.id) ? extra.filter((id) => id !== page.id) : [...extra, page.id];
      anchor = page.id;
    } else if (e.shiftKey && selected) {
      // From the page last clicked, else from the page shown (chosen some other way since: the
      // set opened, a scan, the text's cursor).
      const from = anchor && pages.some((p) => p.id === anchor) ? anchor : selected;
      const a = pages.findIndex((p) => p.id === from), b = pages.findIndex((p) => p.id === page.id);
      const [lo, hi] = a < b ? [a, b] : [b, a];
      extra = pages.slice(lo, hi + 1).map((p) => p.id).filter((id) => id !== selected);
    } else {
      selected = own = page.id;
      extra = [];
      anchor = page.id;
    }
  }

  function key(e: KeyboardEvent) {
    if (e.key !== "ArrowDown" && e.key !== "ArrowUp") return;
    e.preventDefault();
    const i = pages.findIndex((p) => p.id === selected);
    const next = pages[Math.max(0, Math.min(pages.length - 1, i + (e.key === "ArrowDown" ? 1 : -1)))];
    if (next) { selected = own = next.id; extra = []; anchor = next.id; }
  }

  $effect(() => {
    // Keep the shown page in view, after a scan adds one or the keys move.
    const id = selected;
    if (id) list?.querySelector(`[data-page="${id}"]`)?.scrollIntoView({ block: "nearest" });
  });

  // Dragging: pointer events, not HTML drag and drop, which the webview may keep for files.
  let press: { id: string; y: number; pointer: number } | null = null;
  let dragging = $state<{ ids: string[]; to: number } | null>(null);
  /** Where the drop line goes: the pages' own drag, or files dragged in. */
  const dropAt = $derived(dragging ? dragging.to : fileDropAt);

  function down(e: PointerEvent, page: PageRow) {
    if (e.button !== 0 || e.metaKey || e.shiftKey) return;
    press = { id: page.id, y: e.clientY, pointer: e.pointerId };
  }

  function insertion(y: number): number {
    const items = [...list.querySelectorAll<HTMLElement>("[data-page]")];
    for (let i = 0; i < items.length; i++) {
      const r = items[i].getBoundingClientRect();
      if (y < r.top + r.height / 2) return i;
    }
    return items.length;
  }

  function move(e: PointerEvent) {
    if (!press) return;
    if (!dragging) {
      if (Math.abs(e.clientY - press.y) < 6) return;
      list.setPointerCapture(press.pointer);
      const ids = chosen.has(press.id) ? pages.filter((p) => chosen.has(p.id)).map((p) => p.id) : [press.id];
      dragging = { ids, to: insertion(e.clientY) };
    } else {
      dragging = { ...dragging, to: insertion(e.clientY) };
      // Scroll when dragging near the list's ends.
      const r = list.getBoundingClientRect();
      if (e.clientY < r.top + 30) list.scrollTop -= 12;
      else if (e.clientY > r.bottom - 30) list.scrollTop += 12;
    }
  }

  function up() {
    const drag = dragging;
    press = null;
    dragging = null;
    if (!drag) return;
    const from = drag.ids.map((id) => pages.findIndex((p) => p.id === id)).filter((i) => i >= 0);
    // Dropping a block of pages on itself changes nothing.
    const unchanged = from.every((f, k) => f === from[0] + k) && drag.to >= from[0] && drag.to <= from[from.length - 1] + 1;
    if (!unchanged) onmove(from, drag.to);
  }
</script>

<div class="list" bind:this={list} tabindex="0" role="listbox" aria-multiselectable="true" onkeydown={key}
  onpointermove={move} onpointerup={up} onpointercancel={() => { press = null; dragging = null; }}>
  {#each pages as page, i (page.id)}
    {#if dropAt === i}<div class="drop"></div>{/if}
    {#if i > 0}
      <div class="joint" class:on={page.continues} title={page.continues ? t("page-continues-help", { number: page.number, join: shortcut("Mod+J"), keep: shortcut("Mod+Shift+J") }) : undefined}
        aria-label={page.continues ? t("page-continues", { number: page.number }) : undefined} role={page.continues ? "img" : undefined}></div>
    {/if}
    <!-- svelte-ignore a11y_click_events_have_key_events (the list handles the keys) -->
    <div class="page" class:selected={page.id === selected} class:chosen={chosen.has(page.id) && page.id !== selected}
      class:moving={dragging?.ids.includes(page.id)} data-page={page.id} role="option" aria-selected={chosen.has(page.id)} tabindex="-1"
      onpointerdown={(e) => down(e, page)} onclick={(e) => click(e, page)}
      oncontextmenu={(e) => { e.preventDefault(); if (!chosen.has(page.id)) click(e, page); onmenu(page, e.clientX, e.clientY); }}>
      <div class="thumb">
        {#if page.status.kind === "imageMissing"}
          <div class="missing">✕</div>
        {:else}
          <img src={thumbnailUrl(set, page.id, page.version, page.rect, 240)} alt="" draggable="false" loading="lazy" />
        {/if}
      </div>
      <div class="caption" title={statusText(page.status)}>
        <StatusIcon status={page.status} />
        <span>{t("page-number", { number: page.number })}</span>
        {#if page.improving}<span class="ai-mark busy" title={t("ai-improving-mark")}><Icon name="scanTextAi" /></span>{/if}
      </div>
    </div>
  {/each}
  {#if dropAt === pages.length}<div class="drop"></div>{/if}
</div>

<style>
  .list { height: 100%; overflow-y: auto; padding: 10px 12px 20px; box-sizing: border-box; outline: none; }
  .page { padding: 6px; border-radius: 8px; }
  /* The gap between two pages, joined by a link where the text continues. */
  .joint { height: 8px; display: flex; justify-content: center; }
  .joint.on::before { content: ""; width: 4px; height: 14px; margin-top: -3px; border-radius: 2px; background: var(--accent); position: relative; z-index: 1; box-shadow: 0 0 0 2px var(--panel); }
  .page.selected { background: var(--accent); color: white; }
  .page.chosen { background: var(--accent-soft); }
  .page.moving { opacity: 0.45; }
  .thumb { display: flex; justify-content: center; align-items: center; height: 150px; }
  .thumb img { max-width: 100%; max-height: 150px; box-shadow: 0 1px 4px rgba(0, 0, 0, 0.3); background: white; }
  .missing { width: 100px; height: 140px; display: flex; align-items: center; justify-content: center; background: var(--panel-2); color: var(--error); font-size: 24px; }
  .caption { display: flex; gap: 6px; align-items: center; justify-content: center; margin-top: 6px; font-variant-numeric: tabular-nums; }
  .selected :global(.icon.notRead) { background: rgba(255, 255, 255, 0.5); }
  .selected :global(.icon.reading) { color: white; }
  .ai-mark { display: inline-flex; font-size: 13px; color: var(--ai-text); }
  .selected .ai-mark { color: white; }
  .ai-mark.busy { animation: pulse 1.2s ease-in-out infinite; }
  @keyframes pulse { 50% { opacity: 0.3; } }
  .drop { height: 3px; margin: -3px 4px 1px; background: var(--accent); border-radius: 2px; }
</style>
