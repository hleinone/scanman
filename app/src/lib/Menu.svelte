<script lang="ts" module>
  export interface MenuItem { label: string; action: () => void; disabled?: boolean; danger?: boolean; separator?: boolean; /** Its tooltip: what it does, or why it can't. */ hint?: string; /** Its shortcut, as the menu bar shows it (⌘J). */ keys?: string }
</script>

<script lang="ts">
  // A context menu at a point; closes on a choice, a click elsewhere or Escape. Shown at the
  // body's level, above everything (the editor's panels, the bars), and kept inside the window.

  function portal(node: HTMLElement) {
    document.body.append(node);
    return { destroy() { node.remove(); } };
  }

  let { x, y, items, onclose }: { x: number; y: number; items: MenuItem[]; onclose: () => void } = $props();

  let menu: HTMLDivElement;
  let place = $state({ x: 0, y: 0 });

  $effect(() => {
    const r = menu.getBoundingClientRect();
    place = { x: Math.max(4, Math.min(x, innerWidth - r.width - 4)), y: Math.max(4, Math.min(y, innerHeight - r.height - 4)) };
    menu.focus();
  });

  function choose(item: MenuItem) {
    if (item.disabled) return;
    onclose();
    item.action();
  }
</script>

<div class="cover" use:portal role="presentation" onpointerdown={onclose} oncontextmenu={(e) => { e.preventDefault(); onclose(); }}></div>
<div class="menu" use:portal role="menu" tabindex="-1" bind:this={menu} style="left: {place.x}px; top: {place.y}px"
  onkeydown={(e) => e.key === "Escape" && onclose()}>
  {#each items as item}
    {#if item.separator}<hr />{/if}
    <button role="menuitem" class:danger={item.danger} aria-disabled={item.disabled} class:off={item.disabled} title={item.hint} onclick={() => choose(item)}><span>{item.label}</span>{#if item.keys}<span class="keys">{item.keys}</span>{/if}</button>
  {/each}
</div>

<style>
  .cover { position: fixed; inset: 0; z-index: 1000; }
  .menu { position: fixed; z-index: 1001; max-height: calc(100vh - 8px); overflow: auto; min-width: 180px; background: var(--menu-bg); color: var(--text); border: 1px solid var(--line); border-radius: 8px; padding: 4px; box-shadow: 0 8px 24px var(--shadow); outline: none; }
  button { display: flex; justify-content: space-between; gap: 18px; width: 100%; text-align: left; border: none; border-radius: 4px; background: transparent; padding: 4px 10px; }
  button:hover:not(.off) { background: var(--accent); color: white; }
  .keys { color: var(--muted); }
  button:hover:not(.off) .keys { color: white; }
  /* Unavailable, but still hovered for its tooltip (a disabled button may show none). */
  button.off { opacity: 0.45; }
  button.danger { color: var(--error); background: transparent; }
  button.danger:hover:not(.off) { background: var(--error); color: white; }
  hr { border: none; border-top: 1px solid var(--line); margin: 4px 6px; }
</style>
