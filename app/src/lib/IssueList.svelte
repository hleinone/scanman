<script lang="ts">
  // The page check's findings, each with Dismiss ("I've checked this and it's fine") or
  // Restore.
  import type { PageDetail } from "./api";
  import Icon from "./Icon.svelte";
  import { t, tip } from "./i18n";
  import { issueMessage } from "./issues";

  let { page, ondismiss, onimprove }: {
    page: PageDetail;
    ondismiss: (index: number, dismissed: boolean) => void;
    /** Hard-to-read pages suggest Improve with AI; only a press sends anything. */
    onimprove: () => void;
  } = $props();

  const read = $derived(page.status.kind !== "notRead" && page.status.kind !== "reading" && page.status.kind !== "waiting");
</script>

<!-- Only issues: nothing when the page is fine. -->
{#if page.issues.length || !read}
<div class="issues">
  {#if page.issues.length === 0}
    <p class="fine"><span class="muted">{t("check-not-read")}</span></p>
  {:else}
    {#each page.issues as issue (issue.index)}
      <div class="issue" class:dismissed={issue.dismissed}>
        <span class="dot {issue.dismissed ? 'done' : issue.severity}">{issue.dismissed ? "✓" : "!"}</span>
        <span class="message">{issueMessage(issue)}</span>
        {#if issue.kind === "hardToRead" && !issue.dismissed && page.improving === null && !page.aiWaiting}
          <button class="ai" title={tip(t("ai-improve"), undefined, t("ai-improve-help"))} onclick={onimprove}><Icon name="scanTextAi" /> {t("ai-suggest")}</button>
        {/if}
        {#if issue.dismissed}
          <button class="plain" onclick={() => ondismiss(issue.index, false)}>{t("issue-restore")}</button>
        {:else}
          <button onclick={() => ondismiss(issue.index, true)} title={t("issue-dismiss-help")}>{t("issue-dismiss")}</button>
        {/if}
      </div>
    {/each}
  {/if}
</div>
{/if}

<style>
  .issues { padding: 8px 12px; display: grid; gap: 6px; max-height: 40%; overflow: auto; }
  .fine { margin: 2px 0; display: flex; gap: 8px; align-items: center; }
  .issue { display: flex; gap: 8px; align-items: flex-start; line-height: 1.35; }
  .issue .message { flex: 1; padding-top: 1px; }
  .issue.dismissed .message { color: var(--muted); text-decoration: line-through; text-decoration-color: var(--dim); }
  .dot { display: inline-flex; width: 16px; height: 16px; border-radius: 50%; align-items: center; justify-content: center; font-size: 11px; font-weight: 700; color: white; flex: none; margin-top: 1px; }
  .dot.warning { background: var(--warning); }
  .dot.error { background: var(--error); }
  .dot.done { background: var(--neutral); }
</style>
