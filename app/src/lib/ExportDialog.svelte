<script lang="ts">
  // Export: which formats, and where their folder goes. Everything goes into one
  // folder named after the document's title; the Markdown and the web page share its images
  // folder. Several documents exported together each get a folder of their own there. The
  // choices and the destination are remembered. When it's written, the folder is shown in the
  // file manager (for several, the destination).
  import { onMount } from "svelte";
  import { api, isAppError, type ExportFolder, type ExportFormat, type ExportInfo, type ExportWarning, type ExportWords, type SetId } from "./api";
  import { displayed } from "./dates";
  import { errorMessage, locale, t } from "./i18n";

  let { sets, onclose }: { sets: SetId[]; onclose: () => void } = $props();

  const many = $derived(sets.length > 1);

  /** The formats this version writes, in the order they're listed. */
  const FORMATS: ExportFormat[] = ["scansPdf", "textPdf", "markdown", "website", "scanmanDocument"];
  const ids: Record<ExportFormat, string> = { scansPdf: "scans-pdf", textPdf: "text-pdf", markdown: "markdown", website: "website", scanmanDocument: "scanman-document" };

  /** Each document's, in the order of `sets`. */
  let infos = $state<ExportInfo[]>([]);
  /** The first document's: where the export goes and the formats last chosen. */
  const info = $derived(infos[0] ?? null);
  let chosen = $state<ExportFormat[]>([]);
  let destination = $state("");
  /** The folders the documents go into, as they will be named. */
  let folders = $state<ExportFolder[]>([]);
  const folder = $derived(folders[0] ?? null);
  let exporting = $state(false);
  let problem = $state("");
  let sheet = $state<HTMLDivElement>();

  onMount(async () => {
    try {
      const all = await Promise.all(sets.map((s) => api.exportInfo(s)));
      const i = all[0];
      infos = all;
      destination = i.destination;
      const kept = i.formats.filter((f) => FORMATS.includes(f));
      chosen = kept.length ? kept : [FORMATS[0]];
    } catch (e) { show(e); }
  });

  const title = $derived(many ? t("export-many-title", { count: sets.length }) : t("export-title", { title: info?.title ?? "" }));

  $effect(() => { if (info) sheet?.querySelector<HTMLButtonElement>("button.default")?.focus(); });

  function show(e: unknown) {
    problem = isAppError(e) ? errorMessage(e) : String(e);
  }

  // Again whenever the destination changes (and the title with the dialog).
  $effect(() => {
    if (!info || !destination) return;
    const asked = destination;
    api.exportFolders(sets, asked, t("export-untitled")).then((f) => { if (asked === destination) folders = f; }, show);
  });

  function toggle(format: ExportFormat, on: boolean) {
    chosen = FORMATS.filter((f) => (f === format ? on : chosen.includes(f)));
  }

  async function choose() {
    try {
      const picked = await api.chooseFolder(destination, t("export-choose-prompt"));
      if (picked) destination = picked;
    } catch (e) { show(e); }
  }

  function warning(w: ExportWarning): string | null {
    if (w.kind === "imageMissing") return chosen.includes("scansPdf") ? t("export-warning-image-missing", { page: w.page }) : null;
    return t(w.kind === "reading" ? "export-warning-reading" : "export-warning-cut-off", { page: w.page });
  }
  /** Each warning, after its document's title when there are several. */
  const warnings = $derived(infos.flatMap((i) => i.warnings.map(warning).filter((w): w is string => !!w)
    .map((w) => (many ? t("export-warning-of", { title: i.title, warning: w }) : w))));

  /** What an export writes for one document, in the UI's words. */
  function words(i: ExportInfo): ExportWords {
    return {
      untitled: t("export-untitled"),
      original: t("export-original-file", { name: "{name}" }),
      defaultCaption: t("image-area-caption"),
      date: i.date ? t("export-date", { date: displayed(i.date, locale()) }) : "",
      source: i.source ? t("export-source", { source: i.source }) : "",
    };
  }

  async function run() {
    if (!info || !chosen.length || exporting) return;
    exporting = true;
    problem = "";
    try {
      await api.exportSets(sets.map((set, k) => ({ set, words: words(infos[k]) })), chosen, destination);
      onclose();
    } catch (e) {
      show(e);
    } finally {
      exporting = false;
    }
  }

  function key(e: KeyboardEvent) {
    if (e.key === "Escape" && !exporting) { e.preventDefault(); onclose(); }
    if (e.key === "Enter" && !(e.target instanceof HTMLButtonElement)) { e.preventDefault(); void run(); }
  }
</script>

<div class="backdrop" role="presentation" onkeydown={key}>
  <div class="sheet" role="dialog" aria-modal="true" aria-label={title} bind:this={sheet}>
    <h2>{title}</h2>
    {#if info && many}
      <div class="where">
        <span class="muted">{t("export-location")}</span>
        <span class="folder" title={destination}><span class="name destination">{folder?.parent ?? destination}</span></span>
        <button onclick={choose} disabled={exporting}>{t("export-choose")}</button>
      </div>
      <p class="muted note">{t("export-many-note")}</p>
      <ul class="documents">
        {#each infos as i, k (sets[k])}
          {@const f = folders[k]}
          <li title={f?.path}>
            <span class="title">{i.title}</span>
            {#if f}<span class="muted target">{f.name}/{#if f.existing === "update"} · {t("export-many-update")}{/if}</span>{/if}
          </li>
        {/each}
      </ul>
    {:else if info}
      <div class="where">
        <span class="muted">{t("export-location")}</span>
        <span class="folder" title={folder?.path ?? destination}>
          <span class="parent">{folder?.parent ?? destination}</span><span class="name">{folder ? `${folder.name}/` : ""}</span>
        </span>
        <button onclick={choose} disabled={exporting}>{t("export-choose")}</button>
      </div>
      <p class="muted note">
        {#if folder?.existing === "update"}{t("export-folder-update", { name: folder.name })}
        {:else if folder?.existing === "numbered"}{t("export-folder-numbered", { taken: folder.taken ?? "", name: folder.name })}
        {:else}{t("export-folder-note")}{/if}
      </p>
    {/if}
    {#if info}
      <div class="formats">
        {#each FORMATS as format (format)}
          <label>
            <input type="checkbox" checked={chosen.includes(format)} disabled={exporting}
              onchange={(e) => toggle(format, e.currentTarget.checked)} />
            <span>
              <span>{t(`export-${ids[format]}`)}</span>
              <span class="muted help">{t(`export-${ids[format]}-help`)}</span>
            </span>
          </label>
        {/each}
      </div>
      {#if warnings.length}
        <div class="attention">
          <strong>⚠︎ {t("export-attention")}</strong>
          {#each warnings as w (w)}<span>{w}</span>{/each}
        </div>
      {/if}
    {/if}
    {#if problem}<p class="problem" role="alert">{problem}</p>{/if}
    <div class="buttons">
      {#if exporting}<span class="muted progress">{t("export-exporting")}</span>{/if}
      <button onclick={onclose} disabled={exporting}>{t("cancel")}</button>
      <button class="primary default" disabled={!info || !chosen.length || exporting} onclick={run}>{t("export-confirm")}</button>
    </div>
  </div>
</div>

<style>
  .backdrop { position: fixed; inset: 0; background: var(--backdrop); display: flex; justify-content: center; align-items: flex-start; z-index: 100; }
  .sheet { margin-top: 90px; width: 480px; max-width: calc(100vw - 40px); background: var(--surface); border-radius: 10px; padding: 18px 20px 16px; box-shadow: 0 12px 40px var(--shadow); }
  h2 { margin: 0 0 14px; font-size: 15px; overflow-wrap: anywhere; }
  .where { display: flex; align-items: center; gap: 8px; }
  /* Cut in the middle: the path up to the folder gives way first, then the folder's name. */
  .folder { flex: 1; min-width: 0; display: flex; white-space: nowrap; font-family: ui-monospace, Menlo, monospace; font-size: 12px; }
  .parent { flex: 0 1 auto; min-width: 1.5em; overflow: hidden; text-overflow: ellipsis; color: var(--muted); }
  .name { flex: none; max-width: 75%; overflow: hidden; text-overflow: ellipsis; font-weight: 600; }
  .note { margin: 6px 0 12px; font-size: 12px; }
  .destination { max-width: none; flex: 0 1 auto; }
  /* The documents exported together, each with the folder it goes into. */
  .documents { list-style: none; margin: 0 0 12px; padding: 0; max-height: 160px; overflow-y: auto; display: grid; gap: 4px; }
  .documents li { display: flex; gap: 10px; align-items: baseline; min-width: 0; }
  .documents .title { flex: 1 1 auto; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .documents .target { flex: 0 1 auto; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-family: ui-monospace, Menlo, monospace; font-size: 12px; }
  .formats { display: grid; gap: 10px; border-top: 1px solid var(--line); padding-top: 12px; }
  label { display: flex; gap: 8px; align-items: flex-start; }
  label input { margin-top: 2px; }
  label > span { display: grid; gap: 2px; }
  .help { font-size: 12px; line-height: 1.35; }
  .attention { display: grid; gap: 2px; margin-top: 12px; font-size: 12px; }
  .attention strong { color: var(--warning-text); font-size: 13px; }
  .problem { color: var(--error); margin: 12px 0 0; }
  .buttons { display: flex; justify-content: flex-end; align-items: center; gap: 8px; margin-top: 16px; }
  .progress { margin-right: auto; }
  .muted { color: var(--muted); }
</style>
