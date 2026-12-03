<script lang="ts">
  import { onMount } from "svelte";

  let { src }: { src: string } = $props();

  let box: HTMLDivElement;
  let natural = $state({ w: 0, h: 0 });
  let view = $state({ scale: 1, x: 0, y: 0 });
  // The quad's corners in image pixels: top-left, top-right, bottom-right, bottom-left.
  let quad = $state<{ x: number; y: number }[]>([]);

  function loaded(e: Event) {
    const img = e.target as HTMLImageElement;
    natural = { w: img.naturalWidth, h: img.naturalHeight };
    const { w, h } = natural;
    quad = [
      { x: w * 0.08, y: h * 0.06 }, { x: w * 0.92, y: h * 0.08 },
      { x: w * 0.9, y: h * 0.94 }, { x: w * 0.1, y: h * 0.92 },
    ];
    fitPage();
  }

  function fitPage() {
    const s = Math.min(box.clientWidth / natural.w, box.clientHeight / natural.h) * 0.95;
    view = { scale: s, x: (box.clientWidth - natural.w * s) / 2, y: (box.clientHeight - natural.h * s) / 2 };
  }

  function fitWidth() {
    const s = box.clientWidth / natural.w;
    view = { scale: s, x: 0, y: 0 };
  }

  function zoomAt(factor: number, cx: number, cy: number) {
    const s = Math.min(20, Math.max(0.05, view.scale * factor));
    const f = s / view.scale;
    view = { scale: s, x: cx - (cx - view.x) * f, y: cy - (cy - view.y) * f };
  }

  function local(e: { clientX: number; clientY: number }) {
    const r = box.getBoundingClientRect();
    return { x: e.clientX - r.left, y: e.clientY - r.top };
  }

  function wheel(e: WheelEvent) {
    e.preventDefault();
    // A trackpad pinch arrives as a wheel event with ctrlKey; its deltas are small.
    const k = e.ctrlKey ? 0.01 : 0.002;
    const p = local(e);
    zoomAt(Math.exp(-e.deltaY * k), p.x, p.y);
  }

  // WebKit's own pinch events, in case they come instead of ctrl+wheel.
  let gestureStart = 1;
  function gesture(e: Event & { scale?: number; clientX?: number; clientY?: number }) {
    e.preventDefault();
    if (e.type === "gesturestart") { gestureStart = view.scale; return; }
    const p = local({ clientX: e.clientX ?? 0, clientY: e.clientY ?? 0 });
    zoomAt((gestureStart * (e.scale ?? 1)) / view.scale, p.x, p.y);
  }

  // The page is drawn with translate(view.x, view.y) scale(view.scale) from the top-left corner,
  // so a point in image pixels is at view + scale * point in the box; this is its exact inverse.
  function toImage(p: { x: number; y: number }) {
    return { x: (p.x - view.x) / view.scale, y: (p.y - view.y) / view.scale };
  }

  // Corners follow the pointer's absolute position (plus where on the handle it was grabbed),
  // so they stay under the cursor whatever the zoom.
  let drag:
    | { kind: "pan"; last: { x: number; y: number } }
    | { kind: "corner"; i: number; dx: number; dy: number }
    | null = null;

  function down(e: PointerEvent, corner?: number) {
    e.stopPropagation();
    // Capture on the box, which has the move handler: the handle's events would otherwise
    // reach it twice, once from the handle and once bubbled.
    box.setPointerCapture(e.pointerId);
    const p = local(e);
    if (corner === undefined) {
      drag = { kind: "pan", last: p };
    } else {
      const at = toImage(p);
      drag = { kind: "corner", i: corner, dx: quad[corner].x - at.x, dy: quad[corner].y - at.y };
    }
  }

  function move(e: PointerEvent) {
    if (!drag) return;
    const p = local(e);
    if (drag.kind === "pan") {
      view = { ...view, x: view.x + p.x - drag.last.x, y: view.y + p.y - drag.last.y };
      drag.last = p;
    } else {
      const at = toImage(p);
      quad[drag.i] = { x: at.x + drag.dx, y: at.y + drag.dy };
    }
  }

  function up() { drag = null; }

  onMount(() => {
    for (const t of ["gesturestart", "gesturechange"]) box.addEventListener(t, gesture as EventListener);
  });
</script>

<div class="scan" bind:this={box} onwheel={wheel} onpointerdown={(e) => down(e)} onpointermove={move} onpointerup={up} role="presentation">
  <div class="page" style="transform: translate({view.x}px, {view.y}px) scale({view.scale}); width: {natural.w}px; height: {natural.h}px">
    <img {src} alt="Scanned page" onload={loaded} draggable="false" />
    {#if quad.length}
      <svg viewBox="0 0 {natural.w} {natural.h}" width={natural.w} height={natural.h}>
        <polygon points={quad.map((p) => `${p.x},${p.y}`).join(" ")} stroke-width={2 / view.scale} />
        {#each quad as p, i}
          <circle cx={p.x} cy={p.y} r={7 / view.scale} stroke-width={2 / view.scale}
            onpointerdown={(e) => down(e, i)} role="presentation" />
        {/each}
      </svg>
    {/if}
  </div>
  <div class="tools">
    <button onclick={fitPage} onpointerdown={(e) => e.stopPropagation()}>Fit Page</button>
    <button onclick={fitWidth} onpointerdown={(e) => e.stopPropagation()}>Fit Width</button>
    <span>{Math.round(view.scale * 100)} %</span>
  </div>
</div>

<style>
  .scan { position: absolute; inset: 0; overflow: hidden; background: #6b6b6b; cursor: grab; touch-action: none; user-select: none; }
  .scan:active { cursor: grabbing; }
  .page { position: absolute; left: 0; top: 0; transform-origin: 0 0; box-shadow: 0 2px 12px rgba(0,0,0,.4); }
  img, svg { position: absolute; left: 0; top: 0; display: block; }
  img { width: 100%; height: 100%; }
  polygon { fill: rgba(30, 120, 255, 0.12); stroke: #1e78ff; }
  circle { fill: white; stroke: #1e78ff; cursor: move; }
  .tools { position: absolute; left: 10px; bottom: 10px; display: flex; gap: 6px; align-items: center; background: rgba(255,255,255,.9); padding: 5px 8px; border-radius: 6px; }
</style>
