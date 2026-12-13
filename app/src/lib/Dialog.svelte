<script lang="ts">
  // A modal sheet: title, optional text, the caller's content, and buttons. Return confirms,
  // Escape cancels.
  import type { Snippet } from "svelte";
  import { t } from "./i18n";

  let {
    title,
    detail = "",
    confirm,
    confirmKind = "primary",
    canConfirm = true,
    cancel = "",
    other = "",
    onconfirm,
    oncancel,
    onother,
    children,
  }: {
    title: string;
    detail?: string;
    confirm: string;
    confirmKind?: "primary" | "danger";
    canConfirm?: boolean;
    /** The cancel button's name, when not Cancel. */
    cancel?: string;
    /** A third choice, at the left (such as Discard Changes). */
    other?: string;
    onconfirm: () => void;
    oncancel: () => void;
    onother?: () => void;
    children?: Snippet;
  } = $props();

  let sheet: HTMLDivElement;

  function key(e: KeyboardEvent) {
    if (e.key === "Escape") { e.preventDefault(); oncancel(); }
    if (e.key === "Enter" && canConfirm && !(e.target instanceof HTMLSelectElement)) { e.preventDefault(); onconfirm(); }
  }

  $effect(() => {
    const first = sheet.querySelector<HTMLElement>("input, select") ?? sheet.querySelector<HTMLElement>("button.default");
    first?.focus();
    if (first instanceof HTMLInputElement) first.select();
  });
</script>

<div class="backdrop" role="presentation" onkeydown={key}>
  <div class="sheet" role="dialog" aria-modal="true" aria-label={title} bind:this={sheet}>
    <h2>{title}</h2>
    {#if detail}<p>{detail}</p>{/if}
    {#if children}<div class="content">{@render children()}</div>{/if}
    <div class="buttons">
      {#if other}<button class="other" onclick={onother}>{other}</button>{/if}
      <button onclick={oncancel}>{cancel || t("cancel")}</button>
      <button class="{confirmKind} default" disabled={!canConfirm} onclick={onconfirm}>{confirm}</button>
    </div>
  </div>
</div>

<style>
  .backdrop { position: fixed; inset: 0; background: var(--backdrop); display: flex; justify-content: center; align-items: flex-start; z-index: 100; }
  .sheet { margin-top: 90px; width: 420px; background: var(--surface); border-radius: 10px; padding: 18px 20px 16px; box-shadow: 0 12px 40px var(--shadow); }
  h2 { margin: 0 0 8px; font-size: 15px; }
  p { margin: 0 0 12px; color: var(--muted); line-height: 1.4; }
  .content { display: grid; gap: 10px; margin: 12px 0; }
  .buttons { display: flex; justify-content: flex-end; gap: 8px; margin-top: 16px; }
  .buttons .other { margin-right: auto; }
</style>
