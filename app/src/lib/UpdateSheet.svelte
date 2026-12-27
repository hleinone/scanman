<script lang="ts">
  // Check for Updates…: looks for a new version (unless one was `found` already), and when
  // there is one, Update downloads it, with its progress and Cancel, and installs it, after
  // which the application starts again. When something fails, why, Retry and the release page.
  import { onMount } from "svelte";
  import { getName, getVersion } from "@tauri-apps/api/app";
  import { api, isAppError, onUpdateProgress, type AppError, type UpdateProgress, type UpdateView } from "./api";
  import { errorMessage, megabytes, t } from "./i18n";
  import Icon from "./Icon.svelte";

  let { found, importing, onclose }: {
    found: UpdateView | null;
    /** A PDF is being imported: not the time to restart. */
    importing: boolean;
    onclose: () => void;
  } = $props();

  type Step =
    | { kind: "checking" }
    | { kind: "none" }
    | { kind: "found"; version: string }
    | { kind: "downloading"; version: string; progress: UpdateProgress | null }
    | { kind: "failed"; version: string | null; error: AppError };
  // Only what it opened with: this sheet goes on by itself from there.
  // svelte-ignore state_referenced_locally
  let step = $state<Step>(found ? { kind: "found", version: found.version } : { kind: "checking" });

  let app = $state("Scanman");
  let current = $state("");
  let sheet: HTMLDivElement;

  onMount(() => {
    void getName().then((n) => (app = n)).catch(() => {});
    void getVersion().then((v) => (current = v)).catch(() => {});
    if (step.kind === "checking") void check();
    const progress = onUpdateProgress((p) => { if (step.kind === "downloading") step.progress = p; });
    return () => void progress.then((f) => f());
  });

  // The button that goes on gets the focus as the steps change.
  $effect(() => {
    void step.kind;
    (sheet.querySelector<HTMLElement>("button.default") ?? sheet).focus();
  });

  const asError = (e: unknown, code: "updateCheck" | "updateFailed"): AppError =>
    isAppError(e) ? e : { code, page: null, detail: String(e) };

  async function check() {
    step = { kind: "checking" };
    try {
      const update = await api.checkUpdate();
      step = update ? { kind: "found", version: update.version } : { kind: "none" };
    } catch (e) {
      step = { kind: "failed", version: null, error: asError(e, "updateCheck") };
    }
  }

  async function install(version: string) {
    if (importing) {
      step = { kind: "failed", version, error: { code: "updateBusy", page: null, detail: "" } };
      return;
    }
    step = { kind: "downloading", version, progress: null };
    try {
      // True: the application is about to end and start again.
      if (!(await api.installUpdate())) step = { kind: "found", version };
    } catch (e) {
      step = { kind: "failed", version, error: asError(e, "updateFailed") };
    }
  }

  /** Everything is downloaded: it's being installed, which can't be stopped. */
  const installing = $derived(step.kind === "downloading" && !!step.progress?.total && step.progress.done >= step.progress.total);
  const title = $derived(
    step.kind === "none" ? t("update-none-title", { app })
    : step.kind === "checking" || (step.kind === "failed" && !step.version) ? t("menu-check-updates").replace(/\s*…$/, "")
    : t("update-found-title", { app, version: (step as { version: string }).version }));

  function escape(e: KeyboardEvent) {
    if (e.key !== "Escape") return;
    e.preventDefault();
    if (step.kind === "downloading") { if (!installing) void api.cancelUpdate(); }
    else onclose();
  }
</script>

<div class="backdrop" role="presentation" onkeydown={escape}>
  <div class="sheet" role="dialog" aria-modal="true" aria-label={title} tabindex="-1" bind:this={sheet}>
    <h2>{title}</h2>
    <div class="what" role="status">
      {#if step.kind === "checking"}
        <p>{t("update-checking")}</p>
      {:else if step.kind === "none"}
        <p>{t("update-none", { version: current })}</p>
      {:else if step.kind === "found"}
        <p>{t("update-found", { app, current })}</p>
      {:else if step.kind === "downloading"}
        {@const p = step.progress}
        <p>{installing ? t("update-installing", { app })
          : p && !p.total ? megabytes(p.done)
          : t("reading-downloading", { percent: p?.total ? Math.floor((100 * p.done) / p.total) : 0 })}</p>
        <div class="bar"><div style:width="{p?.total ? (100 * p.done) / p.total : 0}%"></div></div>
      {:else}
        <p class="failed" title={step.error.detail ? t("error-details", { detail: step.error.detail }) : undefined}>{errorMessage(step.error)}</p>
        {#if step.error.code !== "updateBusy"}
          <p><button class="link" onclick={() => api.openLink("releases")}>{t("update-releases")} <Icon name="arrowUpRight" /></button></p>
        {/if}
      {/if}
    </div>
    <div class="buttons">
      {#if step.kind === "found"}
        {@const version = step.version}
        <button onclick={onclose}>{t("update-later")}</button>
        <button class="primary default" onclick={() => install(version)}>{t("update-install")}</button>
      {:else if step.kind === "downloading"}
        <button disabled={installing} onclick={() => api.cancelUpdate()}>{t("cancel")}</button>
      {:else if step.kind === "failed"}
        {@const version = step.version}
        <button onclick={onclose}>{t("close")}</button>
        <button class="primary default" onclick={() => (version ? install(version) : check())}>{t("retry")}</button>
      {:else}
        <button class="default" onclick={onclose}>{t("close")}</button>
      {/if}
    </div>
  </div>
</div>

<style>
  .backdrop { position: fixed; inset: 0; background: var(--backdrop); display: flex; justify-content: center; align-items: flex-start; z-index: 110; }
  .sheet { margin-top: 90px; width: 420px; background: var(--surface); border-radius: 10px; padding: 18px 20px 16px; box-shadow: 0 12px 40px var(--shadow); outline: none; }
  h2 { margin: 0 0 8px; font-size: 15px; }
  .what { display: grid; gap: 10px; min-height: 40px; align-content: start; font-variant-numeric: tabular-nums; }
  p { margin: 0; color: var(--muted); line-height: 1.4; }
  .failed { color: var(--error); }
  button.link { border: none; background: none; padding: 0; color: var(--accent-text); cursor: pointer; font: inherit; }
  button.link:hover { text-decoration: underline; background: none; }
  .buttons { display: flex; justify-content: flex-end; gap: 8px; margin-top: 16px; }
</style>
