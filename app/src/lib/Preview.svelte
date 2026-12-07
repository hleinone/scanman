<script lang="ts">
  // The document text as it will be exported: its Markdown rendered by the application
  // (crates/scanman-export/src/preview.rs), with the image areas' pictures and the page
  // markers. Each block knows the lines it comes from, so the preview opens where the text
  // was and the text opens again where the preview was.
  import { onMount, tick } from "svelte";
  import { api, figureUrl, type FigureRef, type SetId } from "./api";
  import { t } from "./i18n";

  let { set, text, figures, startLine = 0, onpage, onfigure, onscroll }: {
    set: SetId;
    text: string;
    figures: FigureRef[];
    /** The text's line (0-based) to show at the top when it opens. */
    startLine?: number;
    /** The page (marker number) at the top of what's shown, when it changes. */
    onpage?: (page: number) => void;
    /** An image was clicked (its area id). */
    onfigure?: (id: string) => void;
    /** Scrolled (or rendered anew). */
    onscroll?: () => void;
  } = $props();

  let scroller: HTMLDivElement;
  let html = $state("");
  let failed = $state(false);

  /** The blocks with the lines they come from (0-based, first and last). */
  function blocks(): { el: HTMLElement; from: number; to: number }[] {
    return [...scroller.querySelectorAll<HTMLElement>(":scope > .content > [data-sourcepos]")].map((el) => {
      const [a, b] = el.dataset.sourcepos!.split("-");
      return { el, from: parseInt(a, 10) - 1, to: parseInt(b, 10) - 1 };
    });
  }

  /** The text's line at the top of what's shown. */
  export function topLine(): number {
    const top = scroller.getBoundingClientRect().top;
    const shown = blocks().find((b) => b.el.getBoundingClientRect().bottom > top + 4);
    return shown?.from ?? 0;
  }

  /** The top of the block with the text's line `line` (or the first after it), in pixels down
   * the scrolled content; null when there's none. */
  export function lineTop(line: number): number | null {
    // The first block ending at or after the line (they're in order), found by halving.
    let [low, high] = [0, rendered.length];
    while (low < high) {
      const mid = (low + high) >> 1;
      if (rendered[mid].to < line) low = mid + 1; else high = mid;
    }
    const block = rendered[low];
    if (!block) return null;
    return block.el.getBoundingClientRect().top - scroller.getBoundingClientRect().top + scroller.scrollTop;
  }

  /** How far it's scrolled, how tall the content is and how much of it shows, in pixels. */
  export function scrollState(): { top: number; height: number; visible: number } {
    return { top: scroller.scrollTop, height: scroller.scrollHeight, visible: scroller.clientHeight };
  }

  /** Brings the block of the text's line `line` (or the first after it) to the top. */
  export function scrollToLine(line: number) {
    const all = blocks();
    const block = all.find((b) => b.to >= line) ?? all.at(-1);
    if (block) scroller.scrollTop += block.el.getBoundingClientRect().top - scroller.getBoundingClientRect().top - 8;
    else scroller.scrollTop = 0;
  }

  /** Brings page `page`'s marker to the top (the start for page 1). */
  export function scrollToPage(page: number) {
    const marker = scroller.querySelector<HTMLElement>(`.page-marker[data-page="${page}"]`);
    if (marker) scroller.scrollTop += marker.getBoundingClientRect().top - scroller.getBoundingClientRect().top - 8;
    else if (page <= 1) scroller.scrollTop = 0;
  }

  /** The blocks as last rendered. */
  let rendered: { el: HTMLElement; from: number; to: number }[] = [];

  let lastPage = 0;
  function scrolled() {
    const top = scroller.getBoundingClientRect().top + scroller.clientHeight / 3;
    let page = 1;
    for (const m of scroller.querySelectorAll<HTMLElement>(".page-marker")) {
      if (m.getBoundingClientRect().top > top) break;
      page = parseInt(m.dataset.page!, 10);
    }
    if (page !== lastPage) { lastPage = page; onpage?.(page); }
    onscroll?.();
  }

  function clicked(e: MouseEvent) {
    // A link would take the window away from the application.
    if ((e.target as HTMLElement).closest("a")) e.preventDefault();
    const figure = (e.target as HTMLElement).closest<HTMLElement>("[data-figure]");
    if (figure) onfigure?.(figure.dataset.figure!);
  }

  async function render() {
    try {
      html = await api.preview(set, text);
      failed = false;
    } catch {
      failed = true;
      return;
    }
    await tick();
    for (const m of scroller.querySelectorAll<HTMLElement>(".page-marker")) {
      m.textContent = t("document-page-marker", { number: parseInt(m.dataset.page!, 10) });
    }
    showFigures(figures);
    for (const missing of scroller.querySelectorAll<HTMLElement>(".missing-figure")) missing.title = t("preview-missing-figure");
    rendered = blocks();
    scrollToLine(startLine);
    scrolled();
  }

  /** The pictures at their areas' addresses, which change with the areas. */
  function showFigures(refs: FigureRef[]) {
    const byId = new Map(refs.map((f) => [f.id, f]));
    for (const img of scroller.querySelectorAll<HTMLImageElement>("img[data-figure]")) {
      const f = byId.get(img.dataset.figure!);
      const src = f ? figureUrl(set, f, 1600) : null;
      if (src && img.getAttribute("src") !== src) img.src = src;
    }
  }

  onMount(() => { void render(); });

  // An image area changed (moved, turned, undone…): its picture again.
  $effect(() => { if (html) showFigures(figures); });
</script>

<div class="preview" bind:this={scroller} onscroll={scrolled} onclick={clicked} role="presentation">
  {#if failed}
    <p class="muted">{t("preview-failed")}</p>
  {/if}
  <div class="content">{@html html}</div>
</div>

<style>
  .preview { position: absolute; inset: 0; overflow: auto; background: var(--surface); padding: 18px 28px 40vh; user-select: text; -webkit-user-select: text; cursor: text; }
  .content { max-width: 720px; margin: 0 auto; font: 15px/1.55 -apple-system, system-ui, "Segoe UI", sans-serif; color: var(--text); }
  .content :global(h1) { font-size: 1.7em; margin: 0.8em 0 0.4em; line-height: 1.2; }
  .content :global(h2) { font-size: 1.35em; margin: 0.9em 0 0.4em; line-height: 1.25; }
  .content :global(h3) { font-size: 1.15em; margin: 0.9em 0 0.3em; }
  .content :global(h4), .content :global(h5), .content :global(h6) { font-size: 1em; margin: 0.9em 0 0.3em; }
  .content :global(p) { margin: 0 0 0.8em; }
  .content :global(img) { display: block; max-width: 100%; margin: 0.6em auto; box-shadow: 0 1px 4px rgba(0, 0, 0, 0.18); cursor: pointer; }
  .content :global(.missing-figure) { display: block; margin: 0.6em 0; padding: 10px 12px; border: 1px dashed var(--missing); border-radius: 6px; color: var(--missing); font-size: 13px; }
  .content :global(.page-marker) { display: flex; align-items: center; gap: 10px; margin: 1.2em 0; color: var(--dim); font-size: 12px; user-select: none; -webkit-user-select: none; }
  .content :global(.page-marker::before), .content :global(.page-marker::after) { content: ""; flex: 1; border-top: 1px solid var(--line-soft); }
  .content :global(table) { border-collapse: collapse; margin: 0 0 1em; font-size: 14px; }
  .content :global(th), .content :global(td) { border: 1px solid var(--line); padding: 4px 8px; }
  .content :global(th) { background: var(--panel-2); }
  .content :global(blockquote) { margin: 0 0 0.8em; padding-left: 12px; border-left: 3px solid var(--line); color: var(--muted); }
  .content :global(code) { font: 13px ui-monospace, "SF Mono", Menlo, monospace; background: var(--code-bg); padding: 1px 4px; border-radius: 4px; }
  .content :global(pre) { background: var(--panel-2); padding: 10px 12px; border-radius: 6px; overflow: auto; }
  .content :global(pre code) { background: none; padding: 0; }
  .content :global(ul), .content :global(ol) { margin: 0 0 0.8em; padding-left: 1.6em; }
  .content :global(a) { color: var(--accent-text); }
  .muted { color: var(--dim); }
</style>
