<script lang="ts">
  // The scan, to pan and zoom, with a mark along each edge where the page check found text
  // or ink running into it (the worst issue not dismissed there).
  import { onMount } from "svelte";
  import type { EdgeMarks } from "./api";
  import { t } from "./i18n";

  let { src, alt, edges }: { src: string; alt: string; edges: EdgeMarks | null } = $props();

  let box: HTMLDivElement;
  let natural = $state({ w: 0, h: 0 });
  let view = $state({ scale: 1, x: 0, y: 0 });
  /** Follows the box's size until the user pans or zooms. */
  let fit = $state<"page" | "width" | null>("page");

  function loaded(e: Event) {
    const img = e.target as HTMLImageElement;
    natural = { w: img.naturalWidth, h: img.naturalHeight };
    if (fit === "width") fitWidth(); else fitPage();
  }

  function fitPage() {
    if (!natural.w) return;
    const s = Math.min(box.clientWidth / natural.w, box.clientHeight / natural.h) * 0.94;
    view = { scale: s, x: (box.clientWidth - natural.w * s) / 2, y: (box.clientHeight - natural.h * s) / 2 };
    fit = "page";
  }

  function fitWidth() {
    if (!natural.w) return;
    const s = (box.clientWidth * 0.98) / natural.w;
    view = { scale: s, x: box.clientWidth * 0.01, y: box.clientWidth * 0.01 };
    fit = "width";
  }

  function zoomAt(factor: number, cx: number, cy: number) {
    const s = Math.min(20, Math.max(0.03, view.scale * factor));
    const f = s / view.scale;
    view = { scale: s, x: cx - (cx - view.x) * f, y: cy - (cy - view.y) * f };
    fit = null;
  }

  function local(e: { clientX: number; clientY: number }) {
    const r = box.getBoundingClientRect();
    return { x: e.clientX - r.left, y: e.clientY - r.top };
  }

  function wheel(e: WheelEvent) {
    e.preventDefault();
    const p = local(e);
    if (e.ctrlKey || e.metaKey) {
      // A trackpad pinch arrives as a wheel event with ctrlKey; its deltas are small.
      zoomAt(Math.exp(-e.deltaY * 0.01), p.x, p.y);
    } else {
      view = { ...view, x: view.x - e.deltaX, y: view.y - e.deltaY };
      fit = null;
    }
  }

  // WebKit's own pinch events, in case they come instead of ctrl+wheel.
  let gestureStart = 1;
  function gesture(e: Event & { scale?: number; clientX?: number; clientY?: number }) {
    e.preventDefault();
    if (e.type === "gesturestart") { gestureStart = view.scale; return; }
    const p = local({ clientX: e.clientX ?? 0, clientY: e.clientY ?? 0 });
    zoomAt((gestureStart * (e.scale ?? 1)) / view.scale, p.x, p.y);
  }

  let pan: { x: number; y: number } | null = null;
  function down(e: PointerEvent) {
    if (e.button !== 0) return;
    box.setPointerCapture(e.pointerId);
    pan = local(e);
  }
  function move(e: PointerEvent) {
    if (!pan) return;
    const p = local(e);
    view = { ...view, x: view.x + p.x - pan.x, y: view.y + p.y - pan.y };
    pan = p;
    fit = null;
  }
  function up() { pan = null; }

  onMount(() => {
    for (const type of ["gesturestart", "gesturechange"]) box.addEventListener(type, gesture as EventListener);
    const resized = new ResizeObserver(() => { if (fit === "page") fitPage(); else if (fit === "width") fitWidth(); });
    resized.observe(box);
    return () => resized.disconnect();
  });

  // Marks are drawn in screen pixels just outside the page, so they show at any zoom.
  const thickness = 6;
  const marks = $derived(
    edges
      ? (["top", "bottom", "left", "right"] as const).filter((e) => edges[e] && edges[e] !== "ok").map((e) => ({ edge: e, severity: edges[e]! }))
      : [],
  );
  function markStyle(edge: "top" | "bottom" | "left" | "right"): string {
    const w = natural.w * view.scale, h = natural.h * view.scale, g = 3;
    switch (edge) {
      case "top": return `left:${view.x}px; top:${view.y - thickness - g}px; width:${w}px; height:${thickness}px`;
      case "bottom": return `left:${view.x}px; top:${view.y + h + g}px; width:${w}px; height:${thickness}px`;
      case "left": return `left:${view.x - thickness - g}px; top:${view.y}px; width:${thickness}px; height:${h}px`;
      case "right": return `left:${view.x + w + g}px; top:${view.y}px; width:${thickness}px; height:${h}px`;
    }
  }
</script>

<div class="scan" bind:this={box} onwheel={wheel} onpointerdown={down} onpointermove={move} onpointerup={up}
  ondblclick={() => (fit === "page" ? fitWidth() : fitPage())} role="presentation" title={t("scan-view-help")}>
  <div class="page" style="transform: translate({view.x}px, {view.y}px) scale({view.scale}); width: {natural.w}px; height: {natural.h}px">
    <img {src} {alt} onload={loaded} draggable="false" />
  </div>
  {#if natural.w}
    {#each marks as m (m.edge)}
      <div class="mark {m.severity}" style={markStyle(m.edge)}></div>
    {/each}
  {/if}
  <div class="tools" role="toolbar" tabindex="-1" onpointerdown={(e) => e.stopPropagation()} ondblclick={(e) => e.stopPropagation()}>
    <button class="plain" class:on={fit === "page"} onclick={fitPage}>{t("fit-page")}</button>
    <button class="plain" class:on={fit === "width"} onclick={fitWidth}>{t("fit-width")}</button>
    <span>{Math.round(view.scale * 100)} %</span>
  </div>
</div>

<style>
  .scan { position: absolute; inset: 0; overflow: hidden; background: #77777c; cursor: grab; touch-action: none; }
  .scan:active { cursor: grabbing; }
  .page { position: absolute; left: 0; top: 0; transform-origin: 0 0; box-shadow: 0 2px 14px rgba(0, 0, 0, 0.45); background: white; }
  img { position: absolute; inset: 0; width: 100%; height: 100%; display: block; }
  .mark { position: absolute; border-radius: 3px; pointer-events: none; }
  .mark.warning { background: var(--warning); }
  .mark.error { background: var(--error); }
  .tools { position: absolute; left: 10px; bottom: 10px; display: flex; gap: 2px; align-items: center; background: rgba(255, 255, 255, 0.92); padding: 3px 8px 3px 3px; border-radius: 7px; box-shadow: 0 1px 4px rgba(0, 0, 0, 0.2); }
  .tools span { margin-left: 6px; color: var(--muted); font-variant-numeric: tabular-nums; }
  .tools .on { color: var(--accent); font-weight: 600; }
</style>
