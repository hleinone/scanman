<script lang="ts">
  // Over the window while a document is written to a file or taken from one: nothing else can be
  // done to it meanwhile.
  let { text }: { text: string } = $props();

  let sheet: HTMLDivElement;
  $effect(() => sheet.focus());
</script>

<div class="backdrop" role="presentation" onkeydown={(e) => e.preventDefault()}>
  <div class="sheet" role="status" tabindex="-1" bind:this={sheet}>{text}</div>
</div>

<style>
  .backdrop { position: fixed; inset: 0; background: var(--backdrop); display: flex; justify-content: center; align-items: flex-start; z-index: 100; }
  .sheet { margin-top: 90px; max-width: 420px; background: var(--surface); border-radius: 10px; padding: 18px 20px; box-shadow: 0 12px 40px var(--shadow); outline: none; overflow-wrap: anywhere; }
</style>
