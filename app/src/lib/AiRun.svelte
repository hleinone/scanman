<script lang="ts">
  // Improve with AI of several pages: how far it is, why it waits, and Stop; when it's
  // finished, how many pages Claude read, and the ones that failed with Retry.
  import type { AiRunView } from "./api";
  import { failureGroups } from "./aiRun";
  import Icon from "./Icon.svelte";
  import { errorMessage, t } from "./i18n";

  let { run, onstop, onclose, onretry, onpage }: {
    run: AiRunView;
    onstop: () => void;
    onclose: () => void;
    onretry: (pages: string[]) => void;
    /** Shows a page. */
    onpage: (page: string) => void;
  } = $props();

  const groups = $derived(failureGroups(run.failed, errorMessage));
</script>

<div class="run" role="status">
  <div class="line">
    <span class="mark"><Icon name="scanTextAi" /></span>
    {#if run.left}
      <span class="what">{t("ai-run-progress", { done: run.total - run.left, total: run.total })}
        {#if run.paused}<span class="why">{t("ai-run-paused", { why: run.paused })}</span>{/if}</span>
      <button title={t("ai-run-stop-help")} onclick={onstop}>{t("ai-run-stop")}</button>
    {:else}
      <span class="what">{t("ai-run-done", { count: run.done })}
        {#if run.failed.length}{t("ai-run-failed", { count: run.failed.length })}{/if}</span>
      {#if run.failed.length}
        <button class="ai" onclick={() => onretry(run.failed.map((f) => f.page))}>{t("ai-run-retry")}</button>
      {/if}
      <button class="icon-button" aria-label={t("close")} onclick={onclose}><Icon name="x" /></button>
    {/if}
  </div>
  {#if run.left}
    <div class="bar"><div style:width="{(100 * (run.total - run.left)) / run.total}%"></div></div>
  {/if}
  {#if groups.length}
    <ul>
      {#each groups as group (group.message)}
        <li>{group.message}
          <span class="numbers">{#each group.pages as p (p.id)}<button class="plain" title={t("page-number", { number: p.number })}
            aria-label={t("page-number", { number: p.number })} onclick={() => onpage(p.id)}>{p.number}</button>{/each}</span></li>
      {/each}
    </ul>
  {/if}
</div>

<style>
  .run { margin: 8px 12px 0; padding: 6px 6px 6px 12px; border-radius: 7px; background: var(--ai-soft); border: 1px solid var(--ai-line); display: grid; gap: 6px; font-variant-numeric: tabular-nums; }
  .line { display: flex; align-items: center; gap: 8px; }
  .mark { color: var(--ai-text); }
  .what { flex: 1; }
  .why { color: var(--warning-text); }
  .bar { margin-right: 6px; }
  .bar > div { background: var(--ai); }
  ul { margin: 0; padding: 0 0 2px 18px; max-height: 120px; overflow-y: auto; }
  .numbers button { padding: 1px 5px; color: var(--ai-text); font-weight: 500; }
</style>
