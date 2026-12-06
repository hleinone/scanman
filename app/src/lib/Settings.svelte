<script lang="ts">
  // Settings: the application's language (switched at once), the language new sets start in,
  // the scan settings, the language packs, and AI assist: how to get an Anthropic API key, the
  // key itself (saved in the system's keychain, never shown again), and a test that costs
  // nothing.
  import { onMount } from "svelte";
  import { api, isAppError, type AiKeyView, type LanguageChoice, type ScannerView } from "./api";
  import { errorMessage, languageName, locale, ownName, t, UI_LANGUAGES, useLanguage } from "./i18n";

  let { scanner, languages, onmanage, onclose }: {
    scanner: ScannerView | null;
    languages: LanguageChoice[];
    /** Opens Manage Languages (instead of Settings). */
    onmanage: () => void;
    onclose: () => void;
  } = $props();

  let uiLanguage = $state("");
  let newSetLanguage = $state("");
  onMount(async () => {
    [uiLanguage, newSetLanguage] = await Promise.all([api.uiLanguage().then((l) => l ?? ""), api.lastLanguage()]);
  });

  function chooseUiLanguage(language: string) {
    uiLanguage = language;
    useLanguage(language || null);
    void api.setUiLanguage(language || null);
  }

  /** What new sets can start in: the downloaded languages, and detecting among two or more. */
  const setLanguages = $derived.by(() => {
    const downloaded = languages.filter((l) => l.tag !== "und" && l.downloaded)
      .map((l) => l.tag).sort((a, b) => languageName(a).localeCompare(languageName(b), locale()));
    return downloaded.length >= 2 ? ["und", ...downloaded] : downloaded;
  });

  function chooseSetLanguage(language: string) {
    newSetLanguage = language;
    void api.setLastLanguage(language);
  }

  const scan = (dpi: number, color: boolean) => void api.setScanSettings(dpi, color, null);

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
    <label class="choose">
      {t("settings-set-language")}
      {#if setLanguages.length}
        <select value={newSetLanguage} onchange={(e) => chooseSetLanguage(e.currentTarget.value)}>
          {#if newSetLanguage && !setLanguages.includes(newSetLanguage)}<option value={newSetLanguage} disabled>{t("language-missing", { language: languageName(newSetLanguage) })}</option>{/if}
          {#each setLanguages as tag (tag)}
            <option value={tag}>{languageName(tag)}</option>
          {/each}
        </select>
      {:else}
        <span class="muted">{t("language-none")}</span>
      {/if}
    </label>
    <p>{t("settings-set-language-help")}</p>

    <h3>{t("settings-scanning")}</h3>
    {#if scanner}
      <div class="choose">
        {t("resolution")}
        <span class="options">
          {#each [150, 300, 600] as dpi (dpi)}
            <label><input type="radio" name="settings-dpi" checked={scanner.dpi === dpi} onchange={() => scan(dpi, scanner!.color)} /> {t(`dpi-${dpi}`)}</label>
          {/each}
        </span>
      </div>
      <div class="choose">
        {t("color-mode")}
        <span class="options">
          <label><input type="radio" name="settings-color" checked={!scanner.color} onchange={() => scan(scanner!.dpi, false)} /> {t("color-gray")}</label>
          <label><input type="radio" name="settings-color" checked={scanner.color} onchange={() => scan(scanner!.dpi, true)} /> {t("color-color")}</label>
        </span>
      </div>
    {/if}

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
              <button class="link" onclick={() => api.openLink(step.link)}>{t(step.label)} ↗</button>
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
  .backdrop { position: fixed; inset: 0; background: rgba(0, 0, 0, 0.2); display: flex; justify-content: center; align-items: flex-start; z-index: 110; }
  .sheet { margin-top: 60px; width: 520px; outline: none; max-height: calc(100vh - 120px); overflow: auto; display: flex; flex-direction: column; gap: 10px;
    background: white; border-radius: 10px; padding: 18px 20px 16px; box-shadow: 0 12px 40px rgba(0, 0, 0, 0.3); user-select: text; -webkit-user-select: text; }
  h2 { margin: 0; font-size: 15px; }
  h3 { margin: 8px 0 0; font-size: 13px; padding-top: 10px; border-top: 1px solid var(--line); }
  h2 + h3 { border-top: none; padding-top: 0; }
  .choose { display: grid; grid-template-columns: 190px 1fr; align-items: center; gap: 8px; }
  .choose select { font: inherit; justify-self: start; max-width: 100%; }
  .options { display: grid; gap: 3px; }
  div.choose { align-items: start; }
  .options label { display: flex; align-items: center; gap: 6px; }
  input[type="radio"] { accent-color: var(--accent); margin: 0; }
  .ai { color: var(--ai); }
  p { margin: 0; color: var(--muted); line-height: 1.4; }
  .steps { line-height: 1.45; }
  ol { margin: 4px 0 0; padding-left: 20px; display: grid; gap: 3px; }
  button.link { border: none; background: none; padding: 0 2px; color: var(--accent); cursor: pointer; font: inherit; }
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
