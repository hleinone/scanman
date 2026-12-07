<script lang="ts">
  import type { PageStatus } from "./api";
  import { statusText } from "./issues";

  let { status }: { status: PageStatus } = $props();
</script>

<span class="icon {status.kind}" title={statusText(status)} aria-label={statusText(status)}>
  {#if status.kind === "reading"}<span class="spinner"></span>
  {:else if status.kind === "ok"}✓
  {:else if status.kind === "warning" || status.kind === "error"}!
  {:else if status.kind === "imageMissing"}✕
  {:else if status.kind === "waiting"}↓
  {:else}·{/if}
</span>

<style>
  .icon { display: inline-flex; width: 16px; height: 16px; border-radius: 50%; align-items: center; justify-content: center; font-size: 11px; font-weight: 700; color: white; background: #a8a8ad; flex: none; }
  .ok { background: var(--ok); }
  .warning { background: var(--warning); }
  .error, .imageMissing { background: var(--error); }
  .waiting { background: var(--accent); }
  .reading { background: transparent; color: var(--accent-text); }
  .reading .spinner { width: 9px; height: 9px; }
  .notRead { background: var(--neutral-soft); }
</style>
