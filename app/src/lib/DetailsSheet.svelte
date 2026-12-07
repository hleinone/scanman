<script lang="ts">
  // The document's details (title, author, date…), written into the exports' metadata, never
  // their text. Saved shortly after typing stops, and when the sheet closes. ✦ Suggest asks
  // Claude: empty fields are filled, and what would replace written ones is shown to use.
  import { onDestroy, onMount } from "svelte";
  import DatePicker from "./DatePicker.svelte";
  import Icon from "./Icon.svelte";
  import { api, isAppError, type DatePrecision, type Details, type SetId, type SuggestedDetails } from "./api";
  import { displayed, monthName, parts, storedMonth, storedYear, typedDay } from "./dates";
  import { errorMessage, languageName, locale, t } from "./i18n";

  let { set, onclose }: { set: SetId; onclose: () => void } = $props();

  /** The languages in the menu; any other can be typed with Other…. */
  const MENU_LANGUAGES = ["fi", "sv", "en", "de", "ru", "fr", "et", "no", "da", "la"];
  const OTHER = "\u0000other";

  let draft = $state<Details | null>(null);
  let saved = "";
  let defaults = $state({ title: "", language: "" });
  let otherLanguage = $state(false);
  let suggesting = $state(false);
  let suggestion = $state<SuggestedDetails | null>(null);
  let problem = $state("");
  /** What was typed in the day or year field couldn't be read. */
  let invalid = $state("");
  let saveTimer: ReturnType<typeof setTimeout> | undefined;
  let calendarOpen = $state(false);
  let calendarButton = $state<HTMLButtonElement>();
  function closeCalendar() {
    calendarOpen = false;
    calendarButton?.focus();
  }

  onMount(async () => {
    const view = await api.details(set);
    draft = view.details;
    saved = JSON.stringify(view.details);
    defaults = { title: view.defaultTitle, language: view.defaultLanguage };
    otherLanguage = draft.language !== "" && !MENU_LANGUAGES.includes(draft.language);
  });

  $effect(() => {
    // Typing: saved once it stops for a moment.
    const now = JSON.stringify(draft);
    if (!draft || now === saved) return;
    clearTimeout(saveTimer);
    saveTimer = setTimeout(() => void save(), 800);
  });

  async function save() {
    clearTimeout(saveTimer);
    if (!draft) return;
    const now = JSON.stringify(draft);
    if (now === saved) return;
    saved = now;
    try { await api.setDetails(set, $state.snapshot(draft)); } catch (e) { show(e); }
  }

  function show(e: unknown) {
    problem = isAppError(e) ? errorMessage(e) : String(e);
  }

  function close() {
    if (suggesting) void api.cancelSuggestDetails();
    void save();
    onclose();
  }

  onDestroy(() => clearTimeout(saveTimer));

  // MARK: ✦ Suggest

  async function suggest() {
    problem = "";
    suggestion = null;
    await save();
    suggesting = true;
    try {
      const result = await api.suggestDetails(set);
      draft = result.details;
      saved = JSON.stringify(result.details);
      otherLanguage = draft.language !== "" && !MENU_LANGUAGES.includes(draft.language);
      suggestion = result.leftover;
    } catch (e) {
      if (!(isAppError(e) && e.code === "aiCancelled")) show(e);
    } finally {
      suggesting = false;
    }
  }

  async function useSuggestion() {
    if (!suggestion) return;
    await save();
    try {
      draft = await api.acceptDetailsSuggestion(set, $state.snapshot(suggestion));
      saved = JSON.stringify(draft);
      otherLanguage = draft.language !== "" && !MENU_LANGUAGES.includes(draft.language);
      suggestion = null;
    } catch (e) { show(e); }
  }

  // MARK: Fields

  const date = $derived(parts(draft?.date ?? ""));

  async function setPrecision(precision: DatePrecision) {
    if (!draft) return;
    invalid = "";
    draft.date = await api.dateWithPrecision(draft.date, precision);
  }

  async function typedDate(typed: string) {
    if (!draft) return;
    const stored = await api.dateFromTyped(typed);
    if (stored && parts(stored).precision === "day") { invalid = ""; draft.date = stored; }
    else invalid = t("details-date-invalid", { typed });
  }

  function typedYear(typed: string, month: number | null) {
    if (!draft) return;
    const year = parseInt(typed.trim(), 10);
    if (!/^\d{1,4}$/.test(typed.trim()) || year < 1) { invalid = t("details-year-invalid", { typed }); return; }
    invalid = "";
    draft.date = month ? storedMonth(year, month) : storedYear(year);
  }

  const languageChoice = $derived(otherLanguage ? OTHER : (draft?.language || defaults.language));
  const languageMenu = $derived(
    MENU_LANGUAGES.includes(defaults.language) || !defaults.language ? MENU_LANGUAGES : [defaults.language, ...MENU_LANGUAGES],
  );

  function chooseLanguage(value: string) {
    if (!draft) return;
    otherLanguage = value === OTHER;
    if (!otherLanguage) draft.language = value === defaults.language ? "" : value;
  }

  function key(e: KeyboardEvent) {
    if (e.key === "Escape") { e.preventDefault(); close(); }
  }
</script>

<div class="backdrop" role="presentation" onkeydown={key} onclick={(e) => { if (e.target === e.currentTarget) close(); }}>
  <div class="sheet" role="dialog" aria-modal="true" aria-label={t("details-title")}>
    <div class="head">
      <h2>{t("details-title")}</h2>
      <div class="spacer"></div>
      {#if suggesting}
        <span class="muted">{t("details-suggesting")}</span>
        <button onclick={() => api.cancelSuggestDetails()}>{t("cancel")}</button>
      {:else}
        <button class="ai" title={t("details-suggest-help")} disabled={!draft} onclick={suggest}><Icon name="sparkle" /> {t("details-suggest")}</button>
      {/if}
    </div>
    <p class="muted caption">{t("details-caption")}</p>
    {#if problem}<p class="problem" role="alert">{problem}</p>{/if}
    {#if suggestion}
      <div class="suggestion">
        <div class="suggestion-head"><span class="ai-spark">✦</span> {t("details-suggestion")}</div>
        {#if suggestion.description}<p>{suggestion.description}</p>{/if}
        {#if suggestion.keywords.length}<p class="muted">{suggestion.keywords.join(", ")}</p>{/if}
        {#if suggestion.author}<p>{t("details-author")}: {suggestion.author}</p>{/if}
        {#if suggestion.date}<p>{t("details-date")}: {displayed(suggestion.date, locale())}</p>{/if}
        {#if suggestion.language}<p>{t("details-language")}: {languageName(suggestion.language)}</p>{/if}
        <div class="row">
          <button class="ai-primary" onclick={useSuggestion}>{t("details-use")}</button>
          <button onclick={() => (suggestion = null)}>{t("details-dismiss")}</button>
        </div>
      </div>
    {/if}
    {#if draft}
      <div class="form">
        <label for="d-title">{t("details-title-field")}</label>
        <input id="d-title" bind:value={draft.title} placeholder={defaults.title} />

        <label for="d-author">{t("details-author")}</label>
        <input id="d-author" bind:value={draft.author} placeholder={t("details-author-placeholder")} />

        <label for="d-precision">{t("details-date")}</label>
        <div>
          <div class="row">
            <select id="d-precision" value={date.precision} onchange={(e) => setPrecision(e.currentTarget.value as DatePrecision)}>
              <option value="day">{t("details-date-day")}</option>
              <option value="month">{t("details-date-month")}</option>
              <option value="year">{t("details-date-year")}</option>
              <option value="none">{t("details-date-none")}</option>
            </select>
            {#if date.precision === "day"}
              {#key draft.date}
                <input class="day" value={typedDay(draft.date, locale())} placeholder={t("details-date-placeholder")}
                  title={t("details-date-typed-help")} aria-label={t("details-date")}
                  onchange={(e) => typedDate(e.currentTarget.value)} />
              {/key}
              <span class="picker-holder">
                <button bind:this={calendarButton} title={t("details-date-pick")} aria-expanded={calendarOpen}
                  onclick={() => (calendarOpen = !calendarOpen)}>{t("details-date-calendar")}</button>
                {#if calendarOpen}
                  <DatePicker value={draft.date} locale={locale()} onclose={closeCalendar}
                    onpick={(picked) => { if (draft) { invalid = ""; draft.date = picked; } closeCalendar(); }} />
                {/if}
              </span>
            {:else if date.precision === "month"}
              <select value={date.month} aria-label={t("details-date-month")}
                onchange={(e) => { if (draft) draft.date = storedMonth(date.year, parseInt(e.currentTarget.value, 10)); }}>
                {#each Array.from({ length: 12 }, (_, i) => i + 1) as m (m)}
                  <option value={m}>{monthName(m, locale())}</option>
                {/each}
              </select>
              {#key draft.date}
                <input class="year" type="number" min="1" max="9999" value={date.year} aria-label={t("details-date-year")}
                  onchange={(e) => typedYear(e.currentTarget.value, date.month)} />
              {/key}
            {:else if date.precision === "year"}
              {#key draft.date}
                <input class="year" type="number" min="1" max="9999" value={date.year} aria-label={t("details-date-year")}
                  onchange={(e) => typedYear(e.currentTarget.value, null)} />
              {/key}
            {/if}
          </div>
          {#if invalid}<p class="problem small">{invalid}</p>{/if}
        </div>

        <label for="d-language">{t("details-language")}</label>
        <div class="row">
          <select id="d-language" value={languageChoice} onchange={(e) => chooseLanguage(e.currentTarget.value)}>
            {#each languageMenu as code (code)}
              <option value={code}>{languageName(code)}</option>
            {/each}
            <option value={OTHER}>{t("details-language-other")}</option>
          </select>
          {#if otherLanguage}
            <input class="code" bind:value={draft.language} placeholder="smn" title={t("details-language-code-help")} />
          {/if}
        </div>

        <label for="d-description">{t("details-description")}</label>
        <textarea id="d-description" rows="4" bind:value={draft.description} placeholder={t("details-description-placeholder")}></textarea>

        <label for="d-keywords">{t("details-keywords")}</label>
        <input id="d-keywords" value={draft.keywords} placeholder={t("details-keywords-placeholder")}
          oninput={(e) => { if (draft) draft.keywords = e.currentTarget.value.replace(/\r?\n|\r/g, " "); }} />

        <label for="d-source">{t("details-source")}</label>
        <input id="d-source" bind:value={draft.source} placeholder={t("details-source-placeholder")} />
      </div>
    {/if}
    <div class="buttons">
      <button class="primary default" onclick={close}>{t("details-done")}</button>
    </div>
  </div>
</div>

<style>
  .backdrop { position: fixed; inset: 0; background: var(--backdrop); display: flex; justify-content: center; align-items: flex-start; z-index: 100; overflow: auto; }
  .sheet { margin: 60px 0 40px; width: 520px; background: var(--surface); border-radius: 10px; padding: 18px 20px 16px; box-shadow: 0 12px 40px var(--shadow); }
  .head { display: flex; align-items: center; gap: 8px; }
  h2 { margin: 0; font-size: 15px; }
  .spacer { flex: 1; }
  .caption { margin: 6px 0 12px; line-height: 1.4; }
  .muted { color: var(--muted); }
  .problem { color: var(--error); margin: 0 0 10px; line-height: 1.4; }
  .problem.small { font-size: 12px; margin: 4px 0 0; }
  .form { display: grid; grid-template-columns: max-content 1fr; gap: 8px 12px; align-items: center; }
  .form label { color: var(--muted); text-align: right; }
  .form label[for="d-description"] { align-self: start; padding-top: 4px; }
  input, textarea, select { font: inherit; padding: 4px 6px; border: 1px solid var(--line); border-radius: 5px; background: var(--surface); }
  textarea { resize: vertical; min-height: 70px; line-height: 1.4; }
  .row { display: flex; gap: 6px; align-items: center; }
  .day { width: 100px; }
  .year { width: 72px; }
  .code { width: 80px; }
  .picker-holder { position: relative; }
  .suggestion { border: 1px solid var(--ai-line); background: var(--ai-soft); border-radius: 8px; padding: 8px 10px; margin: 0 0 12px; }
  .suggestion p { margin: 0 0 4px; line-height: 1.4; }
  .suggestion-head { color: var(--ai-text); font-weight: 600; margin-bottom: 4px; }
  .suggestion .row { margin-top: 6px; }
  .buttons { display: flex; justify-content: flex-end; gap: 8px; margin-top: 16px; }
</style>
