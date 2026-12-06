<script lang="ts" module>
  /** The icons, drawn on a 16 × 16 grid with 1.5 strokes (a few filled); `dy` moves one
   * whose ink isn't centred on the grid. */
  const ICONS = {
    /** ✦ AI assist. */
    sparkle: { dy: 0.6, fill: "M8 1.2c.5 3.6 1.8 5 5.6 5.6v.4c-3.8.6-5.1 2-5.6 5.6h-.4C7 9.2 5.8 7.8 2 7.2v-.4C5.8 6.2 7 4.8 7.6 1.2z" },
    /** ⟳ Read Again. */
    again: { dy: 0.9, stroke: "M13.12 7.3A5.2 5.2 0 1 1 9.78 3.31 M7.05 4.31 9.78 3.31 8.33 0.8" },
    /** ⟲ Combine Again. */
    combine: { dy: 0.9, stroke: "M2.88 7.3A5.2 5.2 0 1 0 6.22 3.31 M8.95 4.31 6.22 3.31 7.67 0.8" },
    /** ↺ Rotate left: a page and an arrow turning anticlockwise over it. The arrowheads are
     * chevrons on the arc's tangent at its end, their tip where the arc ends. */
    rotateLeft: { stroke: "M3 8.6h6v5.4H3z M13.32 9.34A5.4 5.4 0 0 0 4.18 4.58 M6.77 4.36 4.18 4.58 4.41 1.99" },
    /** ↻ Rotate right. */
    rotateRight: { stroke: "M13 8.6H7v5.4h6z M2.68 9.34A5.4 5.4 0 0 1 11.82 4.58 M9.23 4.36 11.82 4.58 11.59 1.99" },
    /** ✕ Remove. */
    close: { stroke: "M3.5 3.5l9 9 M12.5 3.5l-9 9" },
    /** ↗ Export. */
    export: { stroke: "M5 3.5h7.5V11 M12.5 3.5l-9 9" },
    /** ⓘ Details. */
    info: { stroke: "M8 1.8a6.2 6.2 0 1 1 0 12.4A6.2 6.2 0 0 1 8 1.8z M8 7.2v4.3", fill: "M8.9 4.9a.9.9 0 1 1-1.8 0 .9.9 0 0 1 1.8 0z" },
    /** ◫ Preview. */
    preview: { stroke: "M2 2.8h12v10.4H2z M8 2.8v10.4 M10 6h2.2 M10 8.5h2.2" },
    /** ⇆ Compare. */
    compare: { stroke: "M2.5 5.5h10 M10 3l2.5 2.5L10 8 M13.5 10.5h-10 M6 8l-2.5 2.5L6 13" },
    /** ⤢ Fit Page. */
    fitPage: { stroke: "M9.5 2h4.5v4.5 M14 2 9.5 6.5 M6.5 14H2V9.5 M2 14l4.5-4.5" },
    /** ↔ Fit Width. */
    fitWidth: { stroke: "M1.5 8h13 M4.5 5 1.5 8l3 3 M11.5 5l3 3-3 3" },
    /** ＋▢ Add Image Area. */
    addArea: { dy: 0.45, stroke: "M6 5.5h8v8H6z M3.5 1v5 M1 3.5h5" },
    /** ▢ Page Area. */
    area: { stroke: "M3 2h10v12H3z" },
    /** ⎙ Rescan. */
    rescan: { stroke: "M4.5 6V1.8h7V6 M2 6h12v5.5h-2.5 M4.5 11.5H2 M4.5 9.5h7v4.7h-7z" },
  } as const;
  export type IconName = keyof typeof ICONS;
  export const isIconName = (name: string): name is IconName => name in ICONS;
</script>

<script lang="ts">
  // One icon for buttons, as big as the words beside it and centred on their capitals (font
  // symbols are drawn smaller and lower than letters, differently in every font).
  let { name }: { name: IconName } = $props();
  const icon = $derived(ICONS[name] as { stroke?: string; fill?: string; dy?: number });
</script>

<svg class="icon-svg" viewBox="0 0 16 16" aria-hidden="true"><g transform="translate(0 {icon.dy ?? 0})">
  {#if icon.stroke}<path d={icon.stroke} fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" />{/if}
  {#if icon.fill}<path d={icon.fill} fill="currentColor" />{/if}
</g></svg>

<style>
  /* 1.15em square; its middle at the capitals' middle (about 0.35em over the baseline). */
  .icon-svg { width: 1.15em; height: 1.15em; vertical-align: -0.225em; flex: none; overflow: visible; }
</style>
