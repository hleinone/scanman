<script lang="ts">
  // The Details sheet's calendar, under its Calendar button: ‹ › (a month back or on), the
  // month and the year as menus (the year's lists every year from next year back to year 1,
  // newest first, so old years are a scroll or a typed year away), and the month's days. Only
  // the chosen day is marked; the keyboard's place shows only when moving with the keys. The
  // keys: arrows, PageUp/PageDown (a month, with Shift a year), Home/End, Enter to choose. Esc
  // or a click outside closes it without a change.
  import { onMount, tick } from "svelte";
  import { type Day, MIN_YEAR, addMonths, daysInMonth, monthGrid, moved, same, stored } from "./calendar";
  import { parts } from "./dates";
  import Icon from "./Icon.svelte";
  import { t } from "./i18n";

  let { value, locale, onpick, onclose }: {
    /** The chosen day, stored ("1987-03-14"), or "". */
    value: string;
    locale: string;
    onpick: (stored: string) => void;
    onclose: () => void;
  } = $props();

  /** The first day of the week from the system's region (1 = Monday … 7 = Sunday). */
  const firstDay = (() => {
    try {
      const l = new Intl.Locale(navigator.language) as Intl.Locale & { weekInfo?: { firstDay: number }; getWeekInfo?: () => { firstDay: number } };
      return l.getWeekInfo?.().firstDay ?? l.weekInfo?.firstDay ?? 1;
    } catch { return 1; }
  })();

  /** The day chosen when the calendar opened. */
  const chosen: Day | null = (() => {
    const p = parts(value);
    return p.precision === "day" ? { year: p.year, month: p.month, day: p.day } : null;
  })();
  const today = new Date();
  let cursor = $state<Day>(chosen ?? { year: today.getFullYear(), month: today.getMonth() + 1, day: today.getDate() });
  let popup: HTMLDivElement;

  const format = (options: Intl.DateTimeFormatOptions, month: number, day = 15) =>
    new Intl.DateTimeFormat(locale, { ...options, timeZone: "UTC" }).format(new Date(Date.UTC(2001, month - 1, day, 12)));
  const months = Array.from({ length: 12 }, (_, i) => ({ value: i + 1, name: format({ month: "long" }, i + 1) }));
  /** The weekdays' short names from `firstDay` (1 January 2001 was a Monday). */
  const weekdays = Array.from({ length: 7 }, (_, i) => format({ weekday: "short" }, 1, 1 + ((firstDay - 1 + i) % 7)));
  /** Next year back to year 1, and the cursor's year if it's later. */
  const years = $derived.by(() => {
    const top = Math.max(today.getFullYear() + 1, cursor.year);
    return Array.from({ length: top - MIN_YEAR + 1 }, (_, i) => top - i);
  });
  const grid = $derived(monthGrid(cursor.year, cursor.month, firstDay));

  async function focusCursor() {
    await tick();
    popup?.querySelector<HTMLButtonElement>("[data-cursor]")?.focus();
  }
  onMount(() => void focusCursor());

  function go(d: Day, focus = true) {
    cursor = d;
    if (focus) void focusCursor();
  }
  const at = (year: number, month: number): Day => ({ year, month, day: Math.min(cursor.day, daysInMonth(year, month)) });

  function gridKey(e: KeyboardEvent) {
    const next = moved(cursor, e.key, e.shiftKey, firstDay);
    if (!next) return;
    e.preventDefault();
    go(next);
  }

  function key(e: KeyboardEvent) {
    // Esc closes the calendar only, not the sheet under it (an open menu takes its own Esc).
    if (e.key === "Escape") { e.preventDefault(); e.stopPropagation(); onclose(); }
  }
</script>

<!-- A click outside closes the calendar and does nothing else. -->
<div class="outside" role="presentation" onmousedown={(e) => e.preventDefault()} onclick={(e) => { e.stopPropagation(); onclose(); }}></div>
<div class="calendar" role="dialog" aria-label={t("details-date-pick")} tabindex="-1" bind:this={popup} onkeydown={key}>
  <div class="head">
    <button class="nav" title={t("calendar-previous-month")} aria-label={t("calendar-previous-month")} onclick={() => go(addMonths(cursor, -1), false)}><Icon name="chevronLeft" /></button>
    <button class="nav" title={t("calendar-next-month")} aria-label={t("calendar-next-month")} onclick={() => go(addMonths(cursor, 1), false)}><Icon name="chevronRight" /></button>
    <select class="month" value={cursor.month} aria-label={t("details-date-month")}
      onchange={(e) => go(at(cursor.year, parseInt(e.currentTarget.value, 10)), false)}>
      {#each months as m (m.value)}<option value={m.value}>{m.name}</option>{/each}
    </select>
    <select class="year" value={cursor.year} aria-label={t("details-date-year")} title={t("calendar-year-help")}
      onchange={(e) => go(at(parseInt(e.currentTarget.value, 10), cursor.month), false)}>
      {#each years as y (y)}<option value={y}>{y}</option>{/each}
    </select>
  </div>

  <div class="days" role="grid" tabindex="-1" onkeydown={gridKey}>
    {#each weekdays as w (w)}<span class="weekday" role="columnheader">{w}</span>{/each}
    {#each grid as d, i (i)}
      {#if d}
        <button class="cell" class:other={d.month !== cursor.month} class:chosen={same(d, chosen)}
          data-cursor={same(d, cursor) ? "" : undefined} tabindex={same(d, cursor) ? 0 : -1}
          onclick={() => onpick(stored(d))}>{d.day}</button>
      {:else}<span></span>{/if}
    {/each}
  </div>
</div>

<style>
  .outside { position: fixed; inset: 0; z-index: 120; }
  .calendar { position: absolute; right: 0; top: calc(100% + 4px); z-index: 121; width: 260px; padding: 8px; outline: none;
    background: var(--surface); border: 1px solid var(--line); border-radius: 8px; box-shadow: 0 8px 28px var(--shadow); }
  .head { display: flex; align-items: center; gap: 4px; margin-bottom: 6px; }
  .nav + .nav { margin-right: 4px; }
  .nav { width: 26px; padding: 3px 0; display: inline-flex; align-items: center; justify-content: center; }
  .head select { font-weight: 600; padding: 2px 4px; }
  .month { flex: 1; min-width: 0; }
  .year { font-variant-numeric: tabular-nums; }
  .days { display: grid; grid-template-columns: repeat(7, 1fr); gap: 2px; }
  .weekday { text-align: center; font-size: 11px; color: var(--muted); padding: 2px 0; }
  .cell { padding: 4px 0; border-color: transparent; font-variant-numeric: tabular-nums; }
  .cell.other { color: var(--muted); }
  .cell.chosen { background: var(--accent); border-color: var(--accent); color: white; }
  .cell.chosen:hover { background: var(--accent-hover); }
  .cell:focus-visible { outline: 2px solid var(--accent); outline-offset: 0; }
</style>
