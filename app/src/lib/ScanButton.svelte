<script lang="ts">
  import Icon from "./Icon.svelte";
  // At the top of the pages panel, since it adds pages: the scanner's state over a full-width
  // Scan Page, a split button whose menu has Import Images… and the scan settings (scanner,
  // resolution, colour). The menu opens with no scanner too.
  import type { ScannerView } from "./api";
  import { t } from "./i18n";

  let {
    scanner,
    onscan,
    oncancel,
    onsettings,
    onimport,
  }: {
    scanner: ScannerView | null;
    onscan: () => void;
    oncancel: () => void;
    onsettings: (dpi: number, color: boolean, scanner: string | null) => void;
    onimport: () => void;
  } = $props();

  let open = $state(false);
  const status = $derived(scanner?.status ?? { kind: "looking" as const });
  const busy = $derived(status.kind === "connecting" || status.kind === "scanning");

  const statusLine = $derived.by(() => {
    switch (status.kind) {
      case "looking": return t("scanner-looking");
      case "noScanner": return t("scanner-none");
      case "ready": return status.name;
      case "connecting": return t("scanner-connecting");
      case "scanning": return t("scanner-scanning", { percent: Math.round(status.progress * 100) });
    }
  });
</script>

<div class="scan">
  <div class="status" title={status.kind === "noScanner" ? t("scanner-none-help") : statusLine}>
    {#if status.kind === "looking" || status.kind === "connecting"}<span class="spinner muted"></span>{/if}
    {#if status.kind === "ready"}<span class="ready"></span>{/if}
    {#if status.kind === "noScanner"}<span class="none"></span>{/if}
    <span class="line">{statusLine}</span>
    {#if status.kind === "scanning"}
      <div class="bar"><div style="width: {Math.round(status.progress * 100)}%"></div></div>
    {/if}
  </div>
  <div class="split" role="group" aria-label={t("scan-page")}>
    {#if busy}
      <button onclick={oncancel} title={t("scan-cancel-help")}>{t("scan-cancel")}</button>
    {:else}
      <button class="primary" disabled={status.kind !== "ready"} onclick={onscan} title={t("scan-page-help") + " (⇧⌘S)"}>{t("scan-page")}</button>
    {/if}
    <button class="more" class:primary={!busy} aria-label={t("scan-more")} title={t("scan-more")} aria-haspopup="dialog" aria-expanded={open}
      onclick={() => (open = !open)}>
      <Icon name="chevronDown" />
    </button>
  </div>
  {#if open}
    <div class="cover" role="presentation" onpointerdown={() => (open = false)}></div>
    <div class="popover" role="dialog" aria-label={t("scan-more")} tabindex="-1" onkeydown={(e) => e.key === "Escape" && (open = false)}>
      <button class="item" title={t("import-images-help")} onclick={() => { open = false; onimport(); }}>
        <span>{t("import-images")}</span><span class="keys">⇧⌘I</span>
      </button>
      {#if scanner}
      <hr />
      <label>
        <span>{t("scanner")}</span>
        {#if scanner.scanners.length}
          <select disabled={busy} value={scanner.scanners.find((s) => s.selected)?.id ?? ""}
            onchange={(e) => onsettings(scanner.dpi, scanner.color, e.currentTarget.value)}>
            {#each scanner.scanners as s (s.id)}<option value={s.id}>{s.name}</option>{/each}
          </select>
        {:else}
          <span class="muted">{t("scanner-none")}</span>
        {/if}
      </label>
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
</div>

<style>
  /* As tall as its two lines: the scanner's state and the button. */
  .scan { position: relative; display: flex; flex-direction: column; gap: 6px; }
  .status { display: flex; flex-wrap: wrap; align-items: center; gap: 4px 6px; color: var(--muted); font-size: 12px; min-width: 0; }
  .line { flex: 1; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .status .bar { flex-basis: 100%; }
  .ready, .none { width: 8px; height: 8px; border-radius: 50%; flex: none; }
  .ready { background: var(--ok); }
  .none { background: var(--neutral); }
  /* The scan button and its menu's chevron, joined. */
  .split { display: flex; }
  .split > button:first-child { flex: 1; min-width: 0; overflow: hidden; text-overflow: ellipsis; border-radius: 6px 0 0 6px; }
  .split > .more { border-radius: 0 6px 6px 0; margin-left: -1px; padding: 4px 6px; display: inline-flex; align-items: center; }
  .split > .more.primary { margin-left: 0; border-left: 1px solid rgba(255, 255, 255, 0.35); }
  .split > .more :global(svg) { display: block; }
  .item { display: flex; justify-content: space-between; gap: 16px; width: 100%; border: none; background: none; padding: 5px 8px; margin: -4px -6px; width: calc(100% + 12px); border-radius: 6px; text-align: left; font: inherit; color: inherit; cursor: pointer; }
  .item:hover { background: var(--accent); color: white; }
  .item:hover .keys { color: white; }
  .keys { color: var(--muted); }
  hr { border: none; border-top: 1px solid var(--line); margin: 0; width: 100%; }
  .cover { position: fixed; inset: 0; z-index: 40; }
  .popover { position: absolute; left: 0; top: calc(100% + 6px); z-index: 41; width: 280px; background: var(--surface); border: 1px solid var(--line); border-radius: 10px; padding: 12px 14px; box-shadow: 0 10px 30px var(--shadow); display: grid; gap: 10px; outline: none; }
  .popover > label { display: grid; gap: 4px; }
  fieldset { border: none; margin: 0; padding: 0; display: grid; gap: 4px; }
  legend { padding: 0 0 4px; font-weight: 600; }
  .popover > label > span:first-child { font-weight: 600; }
  .choice { display: flex; gap: 6px; align-items: center; }
  input[type="radio"] { accent-color: var(--accent); margin: 0; }
</style>
