
<script lang="ts" module>
  export { isIconName, type IconName } from "./icons";
</script>

<script lang="ts">
  import { shape, type IconName } from "./icons";
  // One icon for buttons, as big as the words beside it and centred on their capitals (font
  // symbols are drawn smaller and lower than letters, differently in every font).
  let { name }: { name: IconName } = $props();
  const icon = $derived(shape(name));
  /** The grid's side; the stroke is scaled so every icon's line is equally thick. */
  const grid = $derived(icon.grid ?? 16);
</script>

<svg class="icon-svg" viewBox="0 0 {grid} {grid}" aria-hidden="true"><g transform="translate(0 {icon.dy ?? 0})">
  {#if icon.stroke}<path d={icon.stroke} fill="none" stroke="currentColor" stroke-width={1.5 * grid / 16} stroke-linecap="round" stroke-linejoin="round" />{/if}
  {#if icon.fill}<path d={icon.fill} fill="currentColor" />{/if}
</g></svg>
