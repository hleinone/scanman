<script lang="ts">
  // Scan Page, the scanner's state, and the scan settings (scanner, resolution, colour).
  import type { ScannerView } from "./api";
  import { t } from "./i18n";

  let {
    scanner,
    hasPages,
    onscan,
    oncancel,
    onsettings,
  }: {
    scanner: ScannerView | null;
    hasPages: boolean;
    onscan: () => void;
    oncancel: () => void;
    onsettings: (dpi: number, color: boolean, scanner: string | null) => void;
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
  <div class="status" title={status.kind === "noScanner" ? t("scanner-none-help") : ""}>
    {#if status.kind === "looking" || status.kind === "connecting"}<span class="spinner muted"></span>{/if}
    {#if status.kind === "ready"}<span class="ready"></span>{/if}
    {#if status.kind === "noScanner"}<span class="none"></span>{/if}
    <span class="line">{statusLine}</span>
    {#if status.kind === "scanning"}
      <div class="bar"><div style="width: {Math.round(status.progress * 100)}%"></div></div>
    {/if}
  </div>
  {#if busy}
    <button onclick={oncancel}>{t("scan-cancel")}</button>
  {:else}
    <button class="primary" disabled={status.kind !== "ready"} onclick={onscan} title={t("scan-page-help") + " (⇧⌘S)"}>
      {hasPages ? t("scan-page") : t("scan-first-page")}
    </button>
  {/if}
  <button class="plain settings" aria-label={t("scan-settings")} title={t("scan-settings")} aria-expanded={open} onclick={() => (open = !open)}>
    <svg width="16" height="16" viewBox="0 0 16 16" aria-hidden="true"><path fill="currentColor" d="M3 5h10l-5 6z" /></svg>
  </button>
  {#if open && scanner}
    <div class="cover" role="presentation" onpointerdown={() => (open = false)}></div>
    <div class="popover" role="dialog" aria-label={t("scan-settings")} tabindex="-1" onkeydown={(e) => e.key === "Escape" && (open = false)}>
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
    </div>
  {/if}
</div>

<style>
  .scan { position: relative; display: flex; align-items: center; gap: 6px; }
  .status { display: flex; align-items: center; gap: 6px; color: var(--muted); max-width: 260px; }
  .line { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .status .bar { width: 80px; }
  .ready, .none { width: 8px; height: 8px; border-radius: 50%; flex: none; }
  .ready { background: var(--ok); }
  .none { background: #b0b0b5; }
  .settings { padding: 3px 3px; }
  .cover { position: fixed; inset: 0; z-index: 40; }
  .popover { position: absolute; right: 0; top: calc(100% + 6px); z-index: 41; width: 280px; background: white; border: 1px solid var(--line); border-radius: 10px; padding: 12px 14px; box-shadow: 0 10px 30px rgba(0, 0, 0, 0.2); display: grid; gap: 10px; outline: none; }
  .popover > label { display: grid; gap: 4px; }
  fieldset { border: none; margin: 0; padding: 0; display: grid; gap: 4px; }
  legend { padding: 0 0 4px; font-weight: 600; }
  .popover > label > span:first-child { font-weight: 600; }
  .choice { display: flex; gap: 6px; align-items: center; }
  input[type="radio"] { accent-color: var(--accent); margin: 0; }
</style>
