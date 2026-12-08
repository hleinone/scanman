<script lang="ts">
  import Icon from "./Icon.svelte";
  // About: the application's name, version and licence, its website, what it's built with and
  // their licences, and every third-party crate and package in it (src/generated/notices.json,
  // written by scripts/notices.mjs), with a button that opens all their licence texts (the
  // bundle's THIRD-PARTY-NOTICES.txt).
  import { onMount } from "svelte";
  import { getName, getVersion } from "@tauri-apps/api/app";
  import { api } from "./api";
  import { t } from "./i18n";
  import notices from "../generated/notices.json";
  import { LUCIDE_LICENSE } from "./lucideLicense";

  let { onclose }: { onclose: () => void } = $props();

  let name = $state("Scanman 2");
  let version = $state("");
  let sheet: HTMLDivElement;
  onMount(() => {
    sheet.focus();
    void getName().then((n) => (name = n)).catch(() => {});
    void getVersion().then((v) => (version = v)).catch(() => {});
  });

  /** The main parts, by what they do here (a message id) and their licences; `text`: the
   * licence's own words, shown when its name is clicked, for parts copied into the UI. */
  const parts: { name: string; role: string; license: string; text?: string }[] = [
    { name: "Tesseract OCR", role: "about-role-ocr", license: "Apache-2.0" },
    { name: "Leptonica", role: "about-role-images", license: "BSD-2-Clause" },
    { name: "tessdata", role: "about-role-models", license: "Apache-2.0" },
    { name: "Lingua", role: "about-role-detect", license: "Apache-2.0" },
    { name: "Typst", role: "about-role-typeset", license: "Apache-2.0" },
    { name: "krilla", role: "about-role-pdf", license: "MIT OR Apache-2.0" },
    { name: "comrak", role: "about-role-markdown", license: "BSD-2-Clause" },
    { name: "Libertinus", role: "about-role-font", license: "OFL-1.1" },
    { name: "DejaVu", role: "about-role-font", license: "Bitstream Vera" },
    { name: "Tauri", role: "about-role-window", license: "MIT OR Apache-2.0" },
    { name: "CodeMirror", role: "about-role-editor", license: "MIT" },
    { name: "Svelte", role: "about-role-ui", license: "MIT" },
    { name: "Lucide", role: "about-role-icons", license: "ISC, MIT", text: LUCIDE_LICENSE },
    { name: "Fluent", role: "about-role-translations", license: "Apache-2.0" },
  ];
  const all = [...notices.crates, ...notices.packages];
  /** The part whose licence text is shown. */
  let shown = $state<string | null>(null);
</script>

<div class="backdrop" role="presentation" onkeydown={(e) => e.key === "Escape" && onclose()}>
  <div class="sheet" role="dialog" aria-modal="true" aria-label={t("about-title", { app: name })} tabindex="-1" bind:this={sheet}>
    <div class="head">
      <h2>{name}</h2>
      {#if version}<p class="version">{t("about-version", { version })}</p>{/if}
      <p>© 2026 Hannu Leinonen</p>
      <p>{t("about-license", { app: name })}</p>
      <p class="links">
        <button class="link" onclick={() => api.openLink("license")}>{t("about-license-link")} <Icon name="arrowUpRight" /></button>
        <button class="link" onclick={() => api.openLink("website")}>{t("about-website")} <Icon name="arrowUpRight" /></button>
      </p>
    </div>

    <h3>{t("about-built-with")}</h3>
    <table>
      <tbody>
        {#each parts as part (part.name)}
          <tr>
            <td>{part.name}</td><td class="muted">{t(part.role)}</td>
            <td class="license">
              {#if part.text}
                <button class="link" aria-expanded={shown === part.name} onclick={() => (shown = shown === part.name ? null : part.name)}>{part.license} <Icon name={shown === part.name ? "chevronUp" : "chevronDown"} /></button>
              {:else}{part.license}{/if}
            </td>
          </tr>
          {#if part.text && shown === part.name}
            <tr><td colspan="3"><pre class="text">{part.text}</pre></td></tr>
          {/if}
        {/each}
      </tbody>
    </table>

    <h3>{t("about-spelling")}</h3>
    <p class="muted">{t("about-spelling-help", { app: name })}</p>

    <details>
      <summary>{t("about-all", { count: all.length })}</summary>
      <table class="all">
        <tbody>
          {#each all as item (item.name + item.version)}
            <tr><td>{item.name} <span class="muted">{item.version}</span></td><td class="license">{item.license}</td></tr>
          {/each}
        </tbody>
      </table>
    </details>
    <p><button class="link" onclick={() => api.openNotices()}>{t("about-license-texts")} <Icon name="arrowUpRight" /></button></p>

    <div class="buttons">
      <button class="default" onclick={onclose}>{t("close")}</button>
    </div>
  </div>
</div>

<style>
  .backdrop { position: fixed; inset: 0; background: var(--backdrop); display: flex; justify-content: center; align-items: flex-start; z-index: 110; }
  .sheet { margin-top: 60px; width: 520px; max-height: calc(100vh - 120px); overflow: auto; display: flex; flex-direction: column; gap: 8px; outline: none;
    background: var(--surface); border-radius: 10px; padding: 18px 20px 16px; box-shadow: 0 12px 40px var(--shadow); user-select: text; -webkit-user-select: text; }
  .head { text-align: center; display: grid; gap: 3px; }
  h2 { margin: 0; font-size: 17px; }
  h3 { margin: 8px 0 0; font-size: 13px; padding-top: 10px; border-top: 1px solid var(--line); }
  p { margin: 0; line-height: 1.4; }
  .version, .muted { color: var(--muted); }
  .links { display: flex; justify-content: center; gap: 14px; }
  button.link { border: none; background: none; padding: 0 2px; color: var(--accent-text); cursor: pointer; font: inherit; }
  button.link:hover { text-decoration: underline; background: none; }
  table { border-collapse: collapse; width: 100%; font-size: 12px; }
  td { padding: 2px 8px 2px 0; vertical-align: top; }
  td.license { text-align: right; white-space: nowrap; padding-right: 0; }
  details, details + p { font-size: 12px; }
  summary { cursor: pointer; color: var(--accent-text); }
  .all { margin-top: 6px; }
  td.license button.link { font-size: 12px; padding: 0; }
  pre.text { margin: 4px 0 6px; padding: 8px 10px; background: var(--panel); border: 1px solid var(--line); border-radius: 6px; font-size: 11px; white-space: pre-wrap; }
  .all td.license { white-space: normal; max-width: 220px; }
  .buttons { display: flex; justify-content: flex-end; gap: 8px; margin-top: 4px; }
</style>
