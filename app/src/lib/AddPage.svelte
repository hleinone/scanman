<script lang="ts">
  import Icon from "./Icon.svelte";
  // Add Page, an icon at the start of the pages panel's toolbar: its menu scans a page (with
  // the scanner's state, or why it can't) or imports files, and has the scan settings
  // (resolution, colour; the scanner only when there are two or more to choose from). While
  // the scanner works, the icon gives way to its progress, a ring, and Cancel.
  import type { ScannerView } from "./api";
  import { t, tip } from "./i18n";
  import { shortcut } from "./shortcuts";

  let {
    scanner,
    onscan,
    oncancel,
    onsettings,
    onimport,
    label,
  }: {
    scanner: ScannerView | null;
    onscan: () => void;
    oncancel: () => void;
    onsettings: (dpi: number, color: boolean, scanner: string | null) => void;
    onimport: () => void;
    /** Shown beside the icon, as a button with words: the empty page list's Add Page. */
    label?: string;
  } = $props();

  function portal(node: HTMLElement) {
    document.body.append(node);
    return { destroy() { node.remove(); } };
  }

  let open = $state(false);
  let button = $state<HTMLButtonElement>();
  let popover = $state<HTMLDivElement>();
  let place = $state({ x: 0, y: 0 });
  const status = $derived(scanner?.status ?? { kind: "looking" as const });
  const busy = $derived(status.kind === "connecting" || status.kind === "scanning");
  const percent = $derived(status.kind === "scanning" ? Math.round(status.progress * 100) : 0);

  /** The scanner's state, under Scan Page. */
  const statusLine = $derived.by(() => {
    switch (status.kind) {
      case "looking": return t("scanner-looking");
      case "noScanner": return t("scanner-none");
      case "ready": return status.name;
      case "connecting": return t("scanner-connecting");
      case "scanning": return t("scanner-scanning", { percent });
    }
  });

  // Under the button, its left edge with the button's, kept in the window.
  $effect(() => {
    if (!open || !button || !popover) return;
    const b = button.getBoundingClientRect(), r = popover.getBoundingClientRect();
    place = { x: Math.max(4, Math.min(b.left, innerWidth - r.width - 4)), y: b.bottom + 4 };
    popover.focus();
  });

  function choose(action: () => void) {
    open = false;
    action();
  }
</script>

{#if busy}
  <span class="progress" role="progressbar" aria-label={statusLine} aria-valuenow={status.kind === "scanning" ? percent : undefined}
    aria-valuemin={0} aria-valuemax={100} title={statusLine}>
    <svg viewBox="0 0 16 16" aria-hidden="true" class:spinning={status.kind === "connecting"}>
      <circle cx="8" cy="8" r="6" class="track" />
      <circle cx="8" cy="8" r="6" class="done" pathLength="100" stroke-dasharray="{status.kind === 'scanning' ? percent : 25} 100" />
    </svg>
  </span>
  <button class="icon-button" title={tip(t("scan-cancel"), undefined, t("scan-cancel-help"))} aria-label={t("scan-cancel")} onclick={oncancel}><Icon name="x" /></button>
{:else}
  <button bind:this={button} class={label ? "primary add" : "icon-button"} aria-label={label ?? t("add-page")}
    title={tip(label ?? t("add-page"), undefined, t("add-page-help", { scan: shortcut("Mod+Shift+S"), import: shortcut("Mod+Shift+I") }))}
    aria-haspopup="dialog" aria-expanded={open} onclick={() => (open = !open)}><Icon name="filePlus" />{#if label}<span>{label}</span>{/if}</button>
{/if}
{#if open && !busy}
  <div class="cover" use:portal role="presentation" onpointerdown={() => (open = false)}></div>
  <div class="popover" use:portal bind:this={popover} role="dialog" aria-label={t("add-page")} tabindex="-1"
    style="left: {place.x}px; top: {place.y}px" onkeydown={(e) => e.key === "Escape" && (open = false)}>
    <button class="item" disabled={status.kind !== "ready"} title={status.kind === "noScanner" ? t("scanner-none-help") : t("scan-page-help")}
      onclick={() => choose(onscan)}>
      <span class="what"><span>{t("scan-page")}</span>
        <span class="state">
          {#if status.kind === "looking"}<span class="spinner muted"></span>{/if}
          {#if status.kind === "ready"}<span class="dot ready"></span>{/if}
          {#if status.kind === "noScanner"}<span class="dot none"></span>{/if}
          <span class="line">{statusLine}</span></span></span>
      <span class="keys">{shortcut("Mod+Shift+S")}</span>
    </button>
    <button class="item" title={t("import-files-help", { keys: shortcut("Mod+Shift+I") })} onclick={() => choose(onimport)}>
      <span>{t("import-files")}</span><span class="keys">{shortcut("Mod+Shift+I")}</span>
    </button>
    {#if scanner}
      <hr />
      <!-- The scanner's state is under Scan Page; a choice only when there is one to make. -->
      {#if scanner.scanners.length > 1}
        <label>
          <span>{t("scanner")}</span>
          <select value={scanner.scanners.find((s) => s.selected)?.id ?? ""}
            onchange={(e) => onsettings(scanner.dpi, scanner.color, e.currentTarget.value)}>
            {#each scanner.scanners as s (s.id)}<option value={s.id}>{s.name}</option>{/each}
          </select>
        </label>
      {/if}
      <fieldset>
        <legend>{t("resolution")}</legend>
        {#each [150, 300, 600] as dpi}
          <label class="choice"><input type="radio" name="dpi" checked={scanner.dpi === dpi} onchange={() => onsettings(dpi, scanner.color, null)} /> {t(`dpi-${dpi}`)}</label>
        {/each}
      </fieldset>
      <fieldset>
        <legend>{t("color-mode")}</legend>
        <label class="choice"><input type="radio" name="color" checked={!scanner.color} onchange={() => onsettings(scanner.dpi, false, null)} /> {t("color-gray")}</label>
        <label class="choice"><input type="radio" name="color" checked={scanner.color} onchange={() => onsettings(scanner.dpi, true, null)} /> {t("color-color")}</label>
      </fieldset>
    {/if}
  </div>
{/if}

<style>
  /* As the other buttons with words, the icon before them. */
  .add { display: inline-flex; align-items: center; justify-content: center; gap: 6px; padding: 4px 10px; max-width: 100%; min-width: 0; }
  .add :global(svg) { display: block; flex: none; }
  .add span { min-width: 0; overflow: hidden; text-overflow: ellipsis; }
  /* Where the icon button was, as big. */
  .progress { box-sizing: border-box; display: inline-flex; align-items: center; justify-content: center; width: 26px; height: 26px; flex: none; }
  .progress svg { width: 16px; height: 16px; transform: rotate(-90deg); }
  .progress circle { fill: none; stroke-width: 2.2; }
  .progress .track { stroke: var(--line); }
  .progress .done { stroke: var(--accent); stroke-linecap: round; transition: stroke-dasharray 0.2s; }
  .progress svg.spinning { animation: spin 1s linear infinite; }
  @keyframes spin { from { transform: rotate(-90deg); } to { transform: rotate(270deg); } }
  .cover { position: fixed; inset: 0; z-index: 1000; }
  .popover { position: fixed; z-index: 1001; width: 280px; background: var(--surface); border: 1px solid var(--line); border-radius: 10px; padding: 10px 14px 12px; box-shadow: 0 10px 30px var(--shadow); display: grid; gap: 10px; outline: none; font-size: 13px; }
  .item { display: flex; justify-content: space-between; align-items: flex-start; gap: 16px; border: none; background: none; padding: 5px 8px; margin: -4px -6px; width: calc(100% + 12px); border-radius: 6px; text-align: left; font: inherit; color: inherit; cursor: pointer; }
  .item:hover:not(:disabled) { background: var(--accent); color: white; }
  .item:hover:not(:disabled) .keys, .item:hover:not(:disabled) .state { color: white; }
  .item:disabled { cursor: default; }
  .item:disabled > .what > span:first-child, .item:disabled .keys { opacity: 0.45; }
  .what { display: grid; gap: 2px; min-width: 0; }
  .state { display: flex; align-items: center; gap: 6px; color: var(--muted); font-size: 12px; min-width: 0; }
  .line { min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .dot { width: 8px; height: 8px; border-radius: 50%; flex: none; }
  .dot.ready { background: var(--ok); }
  .dot.none { background: var(--neutral); }
  .keys { color: var(--muted); }
  hr { border: none; border-top: 1px solid var(--line); margin: 0; width: 100%; }
  .popover > label { display: grid; gap: 4px; }
  fieldset { border: none; margin: 0; padding: 0; display: grid; gap: 4px; }
  legend { padding: 0 0 4px; font-weight: 600; }
  .popover > label > span:first-child { font-weight: 600; }
  .choice { display: flex; gap: 6px; align-items: center; }
  input[type="radio"] { accent-color: var(--accent); margin: 0; }
</style>
