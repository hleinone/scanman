<script lang="ts">
  import Icon from "./Icon.svelte";
  // Fill Gaps: steps through the "[?]" marks of a page's text. The page is shown zoomed to
  // where the gap's row probably is, and the lines around the gap are edited with the mark
  // selected, so typing replaces it. Done returns the edited text; Cancel drops it all.
  import { onMount, tick } from "svelte";
  import { api, thumbnailUrl, type GapLocation, type PageDetail } from "./api";
  import * as gaps from "./gaps";
  import { t } from "./i18n";
  import { shortcut } from "./shortcuts";
  import { wheelAction, zoomKey } from "./wheel";

  let { page, text, ondone, oncancel }: {
    page: PageDetail;
    /** The text whose gaps are filled. */
    text: string;
    ondone: (text: string) => void;
    oncancel: () => void;
  } = $props();

  // MARK: The text

  // svelte-ignore state_referenced_locally
  let lines = $state(text.split("\n"));
  let current = $state<gaps.Position | null>(null);
  let context: [number, number] = [0, 0];
  let editorText = $state("");
  let editor: HTMLTextAreaElement;

  const joined = $derived(lines.join("\n"));
  const all = $derived(gaps.find(joined));
  const counter = $derived.by(() => {
    if (!all.length) return t("gaps-all-filled");
    const done = current ? all.filter((g) => gaps.compare(g, current!) < 0).length : 0;
    return t("gaps-counter", { number: Math.min(done + 1, all.length), count: all.length });
  });
  const nextGap = $derived(
    current ? (gaps.after(current, joined) ?? all.find((g) => gaps.compare(g, current!) !== 0)) : all[0],
  );
  const previousGap = $derived(current ? gaps.before(current, joined) : undefined);

  async function go(gap: gaps.Gap) {
    current = { line: gap.line, column: gap.column };
    context = gaps.contextRange(gap.line, lines.length);
    editorText = lines.slice(context[0], context[1]).join("\n");
    await tick();
    const range = gaps.selection(gap, lines, context[0]);
    editor.focus();
    if (range) editor.setSelectionRange(range[0], range[1]);
    void locate(gap);
  }

  /** The edited lines back into the text. */
  function edited() {
    if (editorText === lines.slice(context[0], context[1]).join("\n")) return;
    ({ lines, range: context } = gaps.replace(context, lines, editorText));
  }

  const next = () => { if (nextGap) void go(nextGap); };
  const previous = () => { if (previousGap) void go(previousGap); };

  function editorKey(e: KeyboardEvent) {
    if (e.key === "Enter" && !e.shiftKey && !e.isComposing) { e.preventDefault(); next(); }
  }

  function key(e: KeyboardEvent) {
    if (e.key === "Escape") { e.preventDefault(); oncancel(); }
    if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "s") { e.preventDefault(); ondone(joined); }
  }

  // MARK: The page

  let location = $state<GapLocation | null>(null);
  let failed = $state(false);
  let asked = 0;

  async function locate(gap: gaps.Gap) {
    const ask = ++asked;
    try {
      const at = await api.locateGap(page.set, page.id, joined, gap.line, gap.column);
      if (ask !== asked) return;
      location = at;
      focusGap();
    } catch {
      if (ask === asked) { location = null; failed = true; fitWhole(); }
    }
  }

  let viewer: HTMLDivElement;
  let natural = $state<{ w: number; h: number } | null>(null);
  let view = $state({ scale: 1, x: 0, y: 0 });
  let whole = $state(true);

  const fitScale = () => natural ? Math.min(viewer.clientWidth / natural.w, viewer.clientHeight / natural.h) : 1;

  function fitWhole() {
    if (!natural) return;
    const s = fitScale();
    view = { scale: s, x: (viewer.clientWidth - natural.w * s) / 2, y: (viewer.clientHeight - natural.h * s) / 2 };
    whole = true;
  }

  function focusGap() {
    if (!natural || !location) { fitWhole(); return; }
    const { row, focus } = location;
    const fit = fitScale();
    // The row's width fills most of the view, within what the image allows.
    const s = Math.max(fit, Math.min(2, (viewer.clientWidth * 0.85) / Math.max(row.width * natural.w, 1)));
    view = { scale: s, x: viewer.clientWidth / 2 - focus.x * natural.w * s, y: viewer.clientHeight / 2 - focus.y * natural.h * s };
    whole = false;
  }

  function zoomAt(factor: number, px: number, py: number) {
    const fit = fitScale();
    const s = Math.max(fit / 2, Math.min(4, view.scale * factor));
    view = { scale: s, x: px - ((px - view.x) * s) / view.scale, y: py - ((py - view.y) * s) / view.scale };
  }

  const middle = () => [viewer.clientWidth / 2, viewer.clientHeight / 2] as const;

  function local(e: { clientX: number; clientY: number }) {
    const r = viewer.getBoundingClientRect();
    return { x: e.clientX - r.left, y: e.clientY - r.top };
  }

  function wheel(e: WheelEvent) {
    e.preventDefault();
    const p = local(e);
    const legacy = (e as WheelEvent & { wheelDeltaY?: number }).wheelDeltaY;
    const action = wheelAction({ deltaX: e.deltaX, deltaY: e.deltaY, deltaMode: e.deltaMode, ctrlKey: e.ctrlKey,
      metaKey: e.metaKey, wheelDeltaY: legacy });
    if (action.kind === "zoom") zoomAt(action.factor, p.x, p.y);
    else view = { ...view, x: view.x + action.dx, y: view.y + action.dy };
  }

  let gestureStart = 1;
  function gesture(e: Event & { scale?: number; clientX?: number; clientY?: number }) {
    e.preventDefault();
    if (e.type === "gesturestart") { gestureStart = view.scale; return; }
    const p = local({ clientX: e.clientX ?? 0, clientY: e.clientY ?? 0 });
    zoomAt((gestureStart * (e.scale ?? 1)) / view.scale, p.x, p.y);
  }

  let drag = $state<{ x: number; y: number; vx: number; vy: number } | null>(null);
  function down(e: PointerEvent) {
    if (e.button !== 0) return;
    viewer.setPointerCapture(e.pointerId);
    drag = { x: e.clientX, y: e.clientY, vx: view.x, vy: view.y };
  }
  function move(e: PointerEvent) {
    if (drag) view = { ...view, x: drag.vx + e.clientX - drag.x, y: drag.vy + e.clientY - drag.y };
  }
  const up = () => (drag = null);

  onMount(() => {
    for (const type of ["gesturestart", "gesturechange"]) viewer.addEventListener(type, gesture as EventListener);
    if (all.length) void go(all[0]);
  });
</script>

<div class="backdrop" role="presentation" onkeydown={key}>
  <div class="sheet" role="dialog" aria-modal="true" aria-label={t("gaps-title")}>
    <div class="head">
      <h2>{t("gaps-title")}</h2>
      <span class="muted counter">{counter}</span>
    </div>

    <div class="viewer" class:dragging={drag !== null} bind:this={viewer} title={t("gaps-view-help", { key: zoomKey })}
      role="presentation" onwheel={wheel} onpointerdown={down} onpointermove={move} onpointerup={up}
      ondblclick={() => (whole ? focusGap() : fitWhole())}>
      <div class="canvas" style:width="{natural?.w ?? 0}px" style:height="{natural?.h ?? 0}px"
        style:transform="translate({view.x}px, {view.y}px) scale({view.scale})">
        <img src={thumbnailUrl(page.set, page.id, page.version, page.rect, 2400)} alt={t("page-image-alt", { number: page.number })}
          draggable="false" onload={(e) => {
            const img = e.currentTarget as HTMLImageElement;
            natural = { w: img.naturalWidth, h: img.naturalHeight };
            if (location) focusGap(); else fitWhole();
          }} />
        {#if location && natural}
          <div class="row" style:left="{location.row.x * 100}%" style:top="{location.row.y * 100}%"
            style:width="{location.row.width * 100}%" style:height="{location.row.height * 100}%"
            style:border-width="{2 / view.scale}px"></div>
          <div class="spot" style:left="{location.focus.x * 100}%" style:top="{location.focus.y * 100}%"
            style:transform="translate(-50%, -50%) scale({1 / view.scale})"></div>
        {/if}
      </div>
      {#if !natural}<div class="loading muted">…</div>{/if}
    </div>

    <div class="tools">
      <button class="icon-button" title={t("gaps-zoom-out")} aria-label={t("gaps-zoom-out")} onclick={() => zoomAt(1 / 1.4, ...middle())}><Icon name="minus" /></button>
      <button class="icon-button" title={t("gaps-zoom-in")} aria-label={t("gaps-zoom-in")} onclick={() => zoomAt(1.4, ...middle())}><Icon name="plus" /></button>
      <button disabled={!location} onclick={focusGap}>{t("gaps-back")}</button>
      <button disabled={whole} onclick={fitWhole}>{t("gaps-whole")}</button>
      <span class="grow"></span>
      {#if location?.approximate || failed}
        <span class="muted small" title={t("gaps-approximate-help")}>ⓘ {t("gaps-approximate")}</span>
      {/if}
    </div>

    <p class="muted small">{t("gaps-editor-help")}</p>
    <textarea bind:this={editor} value={editorText}
      oninput={(e) => { editorText = e.currentTarget.value; edited(); }} onkeydown={editorKey} rows="3"
      spellcheck="false" autocapitalize="off" autocomplete="off" disabled={!current}></textarea>
    <p class="muted tiny">{t("gaps-return-help")}</p>

    <div class="buttons">
      <button disabled={!previousGap} onclick={previous}><Icon name="chevronLeft" /> {t("gaps-previous")}</button>
      <button disabled={!nextGap} title={t("gaps-leave-help")} onclick={next}>{t("gaps-leave")}</button>
      <button disabled={!nextGap} onclick={next}>{t("gaps-next")} <Icon name="chevronRight" /></button>
      <span class="grow"></span>
      <button onclick={oncancel}>{t("cancel")}</button>
      <button class="primary" title={t("gaps-done-help", { keys: shortcut("Mod+S") })} onclick={() => ondone(joined)}>{t("gaps-done")}</button>
    </div>
  </div>
</div>

<style>
  .backdrop { position: fixed; inset: 0; background: var(--backdrop); display: flex; justify-content: center; align-items: flex-start; z-index: 100; }
  .sheet { margin-top: 40px; width: min(760px, calc(100vw - 40px)); background: var(--surface); border-radius: 10px; padding: 16px 20px; box-shadow: 0 12px 40px var(--shadow); display: grid; gap: 8px; }
  .head { display: flex; align-items: baseline; gap: 12px; }
  h2 { margin: 0; font-size: 15px; flex: 1; }
  .counter { font-variant-numeric: tabular-nums; }
  .viewer { position: relative; height: min(380px, calc(100vh - 380px)); min-height: 200px; overflow: hidden; background: var(--canvas); border: 1px solid var(--line); border-radius: 6px; cursor: grab; touch-action: none; }
  .viewer.dragging { cursor: grabbing; }
  .canvas { position: absolute; left: 0; top: 0; transform-origin: 0 0; }
  .canvas img { display: block; width: 100%; height: 100%; box-shadow: 0 1px 4px rgba(0, 0, 0, 0.3); background: white; }
  .row { position: absolute; border: solid var(--ai); background: rgba(175, 82, 222, 0.08); box-sizing: border-box; border-radius: 3px; pointer-events: none; }
  .spot { position: absolute; width: 22px; height: 22px; border: 2px solid var(--ai); border-radius: 50%; pointer-events: none; }
  .loading { position: absolute; inset: 0; display: flex; align-items: center; justify-content: center; }
  .tools, .buttons { display: flex; align-items: center; gap: 6px; }
  .buttons { margin-top: 6px; }
  .grow { flex: 1; }
  p { margin: 0; }
  .small { font-size: 12px; }
  .tiny { font-size: 11px; }
  textarea { font: 13.5px/1.6 ui-monospace, "SF Mono", Menlo, Consolas, monospace; border: 1px solid var(--line); border-radius: 6px; padding: 6px 8px; resize: vertical; user-select: text; -webkit-user-select: text; }
  textarea:focus { outline: 2px solid var(--accent); outline-offset: -1px; }
</style>
