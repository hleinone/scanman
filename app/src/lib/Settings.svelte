<script lang="ts">
  import Icon from "./Icon.svelte";
  // Settings: the application's language (switched at once), whether it looks for new versions, the language packs, and AI assist: how to get an Anthropic API key, the
  // key itself (saved in the system's keychain, never shown again), and a test that costs
  // nothing.
  import { onMount } from "svelte";
  import { api, isAppError, type AiKeyView } from "./api";
  import { errorMessage, ownName, t, UI_LANGUAGES, useLanguage } from "./i18n";
  import { type Appearance, useAppearance } from "./theme";

  let { onmanage, onclose }: {
    /** Opens Manage Languages (instead of Settings). */
    onmanage: () => void;
    onclose: () => void;
  } = $props();

  let uiLanguage = $state("");
  let appearance = $state<Appearance>("system");
  let checkUpdates = $state(true);
  onMount(async () => {
    uiLanguage = (await api.uiLanguage()) ?? "";
    appearance = await api.appearance();
    checkUpdates = await api.checkUpdates();
  });

  const APPEARANCES: Appearance[] = ["system", "light", "dark"];
  function chooseAppearance(a: Appearance) {
    appearance = a;
    useAppearance(a);
    void api.setAppearance(a);
  }

  function chooseUiLanguage(language: string) {
    uiLanguage = language;
    useLanguage(language || null);
    void api.setUiLanguage(language || null);
  }

  let key = $state<AiKeyView>({ saved: false });
  let draft = $state("");
  let testing = $state(false);
  let status = $state<{ ok: true } | { ok: false; message: string; detail: string } | null>(null);
  const trimmed = $derived(draft.trim());

  async function refresh() {
    key = await api.aiKey();
  }
  onMount(() => void refresh());

  async function attempt(action: () => Promise<unknown>, ok = false) {
    try {
      await action();
      status = ok ? { ok: true } : null;
    } catch (e) {
      status = isAppError(e) ? { ok: false, message: errorMessage(e), detail: e.detail } : { ok: false, message: String(e), detail: "" };
    }
    await refresh();
  }

  const save = () => attempt(async () => { await api.saveAiKey(trimmed); draft = ""; });
  const remove = () => attempt(() => api.removeAiKey());
  async function test() {
    testing = true;
    await attempt(() => api.testAiKey(trimmed || null), true);
    testing = false;
  }

  const steps = [
    { text: "ai-key-step-1", link: "console", label: "ai-link-console" },
    { text: "ai-key-step-2", link: "billing", label: "ai-link-billing" },
    { text: "ai-key-step-3", link: "keys", label: "ai-link-keys" },
    { text: "ai-key-step-4" },
  ] as const;

  let sheet: HTMLDivElement;
  onMount(() => sheet.focus());
</script>

<div class="backdrop" role="presentation" onkeydown={(e) => e.key === "Escape" && onclose()}>
  <div class="sheet" role="dialog" aria-modal="true" aria-label={t("settings-title")} tabindex="-1" bind:this={sheet}>
    <h2>{t("settings-title")}</h2>

    <h3>{t("settings-general")}</h3>
    <label class="choose">
      {t("settings-ui-language")}
      <select value={uiLanguage} onchange={(e) => chooseUiLanguage(e.currentTarget.value)}>
        <option value="">{t("settings-ui-language-system")}</option>
        {#each UI_LANGUAGES as tag (tag)}
          <option value={tag}>{ownName(tag)}</option>
        {/each}
      </select>
    </label>
    <div class="choose">
      <span id="appearance-label">{t("settings-appearance")}</span>
      <div class="segmented" role="radiogroup" aria-labelledby="appearance-label">
        {#each APPEARANCES as a (a)}
          <button role="radio" aria-checked={appearance === a} class:on={appearance === a} onclick={() => chooseAppearance(a)}>{t(`settings-appearance-${a}`)}</button>
        {/each}
      </div>
    </div>

    <label class="check">
      <input type="checkbox" checked={checkUpdates}
        onchange={(e) => { checkUpdates = e.currentTarget.checked; void api.setCheckUpdates(checkUpdates); }} />
      <span>{t("settings-updates")}<br /><span class="muted">{t("settings-updates-help", { app: "Scanman" })}</span></span>
    </label>

    <h3>{t("languages-title")}</h3>
    <div class="row">
      <p class="grow">{t("settings-language-packs-help")}</p>
      <button onclick={onmanage}>{t("manage-languages")}</button>
    </div>

    <h3><span class="ai">✦</span> {t("ai-assist")}</h3>
    <p>{t("ai-assist-help")}</p>

    <div class="steps">
      <strong>{t("ai-key-steps")}</strong>
      <ol>
        {#each steps as step (step.text)}
          <li>
            {t(step.text)}
            {#if "link" in step}
              <button class="link" onclick={() => api.openLink(step.link)}>{t(step.label)} <Icon name="arrowUpRight" /></button>
            {/if}
          </li>
        {/each}
      </ol>
    </div>

    <label class="field">
      {t("ai-key")}
      <input type="password" placeholder="sk-ant-…" autocomplete="off" spellcheck="false" bind:value={draft}
        onkeydown={(e) => e.key === "Enter" && trimmed && save()} />
    </label>
    <div class="row">
      {#if key.saved}
        <span class="saved">✓ {t("ai-key-saved")}</span>
      {:else}
        <span class="muted">{t("ai-key-none")}</span>
      {/if}
      <span class="grow"></span>
      <button class="danger-text" disabled={!key.saved} onclick={remove}>{t("remove")}</button>
      <button class="primary" disabled={!trimmed} onclick={save}>{t("ai-key-save")}</button>
    </div>
    <div class="row">
      <button disabled={testing || (!trimmed && !key.saved)} title={t("ai-key-test-help")} onclick={test}>
        {testing ? t("ai-key-testing") : t("ai-key-test")}
      </button>
      {#if status?.ok}
        <span class="saved">✓ {t("ai-key-works")}</span>
      {:else if status}
        <span class="failed" title={status.detail ? t("error-details", { detail: status.detail }) : undefined}>{status.message}</span>
      {/if}
    </div>
    <p class="footer">{t("ai-assist-footer")}</p>

    <div class="buttons">
      <button class="default" onclick={onclose}>{t("close")}</button>
    </div>
  </div>
</div>

<style>
  .backdrop { position: fixed; inset: 0; background: var(--backdrop); display: flex; justify-content: center; align-items: flex-start; z-index: 110; }
  .sheet { margin-top: 60px; width: 520px; outline: none; max-height: calc(100vh - 120px); overflow: auto; display: flex; flex-direction: column; gap: 10px;
    background: var(--surface); border-radius: 10px; padding: 18px 20px 16px; box-shadow: 0 12px 40px var(--shadow); user-select: text; -webkit-user-select: text; }
  h2 { margin: 0; font-size: 15px; }
  h3 { margin: 8px 0 0; font-size: 13px; padding-top: 10px; border-top: 1px solid var(--line); }
  h2 + h3 { border-top: none; padding-top: 0; }
  .choose { display: grid; grid-template-columns: 190px 1fr; align-items: center; gap: 8px; }
  .choose select { font: inherit; justify-self: start; max-width: 100%; }
  .check { display: flex; align-items: baseline; gap: 6px; line-height: 1.4; }
  .check input { margin: 0; flex: none; }
  .segmented { display: inline-flex; justify-self: start; }
  .segmented button { border-radius: 0; margin-left: -1px; padding: 3px 12px; }
  .segmented button:first-child { border-radius: 6px 0 0 6px; margin-left: 0; }
  .segmented button:last-child { border-radius: 0 6px 6px 0; }
  .segmented button.on { background: var(--accent); border-color: var(--accent); color: white; position: relative; }
  .ai { color: var(--ai-text); }
  p { margin: 0; color: var(--muted); line-height: 1.4; }
  .steps { line-height: 1.45; }
  ol { margin: 4px 0 0; padding-left: 20px; display: grid; gap: 3px; }
  button.link { border: none; background: none; padding: 0 2px; color: var(--accent-text); cursor: pointer; font: inherit; }
  button.link:hover { text-decoration: underline; background: none; }
  .field { display: grid; gap: 4px; font-weight: 500; }
  .field input { font: inherit; font-family: ui-monospace, Menlo, monospace; padding: 5px 7px; border: 1px solid var(--line); border-radius: 6px; }
  .field input:focus { outline: 2px solid var(--accent); outline-offset: 0; border-color: var(--accent); }
  .row { display: flex; align-items: center; gap: 8px; min-height: 28px; }
  .grow { flex: 1; }
  .saved { color: var(--ok); }
  .failed { color: var(--error); line-height: 1.35; }
  .muted { color: var(--muted); }
  .danger-text:not(:disabled) { color: var(--error); }
  .footer { font-size: 12px; }
  .buttons { display: flex; justify-content: flex-end; gap: 8px; margin-top: 4px; }
</style>
