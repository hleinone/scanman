// The Details sheet's calendar: a month's days as a grid, worked out without
// JavaScript's Date (which reads years 0–99 as 1900–1999). Years run 1–9999.

export interface Day { year: number; month: number; day: number }

export const MIN_YEAR = 1;
export const MAX_YEAR = 9999;

export const isLeap = (y: number) => (y % 4 === 0 && y % 100 !== 0) || y % 400 === 0;
export function daysInMonth(year: number, month: number): number {
  return [31, isLeap(year) ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1];
}

/** 1 = Monday … 7 = Sunday (the proleptic Gregorian calendar). */
export function weekday({ year, month, day }: Day): number {
  const t = [0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4];
  const y = month < 3 ? year - 1 : year;
  const sunday0 = (y + Math.floor(y / 4) - Math.floor(y / 100) + Math.floor(y / 400) + t[month - 1] + day) % 7;
  return sunday0 === 0 ? 7 : sunday0;
}

const clampYear = (y: number) => Math.min(MAX_YEAR, Math.max(MIN_YEAR, y));

/** `d` moved by `months` whole months (the day kept, or the month's last). */
export function addMonths(d: Day, months: number): Day {
  const index = d.year * 12 + (d.month - 1) + months;
  const year = clampYear(Math.floor(index / 12));
  const month = year === Math.floor(index / 12) ? (index % 12) + 1 : year === MIN_YEAR ? 1 : 12;
  return { year, month, day: Math.min(d.day, daysInMonth(year, month)) };
}

/** Days since 1 January of year 1 (that day is 0). */
export function ordinal({ year, month, day }: Day): number {
  const y = year - 1;
  let n = y * 365 + Math.floor(y / 4) - Math.floor(y / 100) + Math.floor(y / 400);
  for (let m = 1; m < month; m++) n += daysInMonth(year, m);
  return n + day - 1;
}

const LAST = ordinal({ year: MAX_YEAR, month: 12, day: 31 });

/** The day `n` days after 1 January of year 1; null outside 1–9999. */
export function fromOrdinal(n: number): Day | null {
  if (n < 0 || n > LAST) return null;
  let year = Math.floor(n / 365.2425) + 1;
  while (ordinal({ year, month: 1, day: 1 }) > n) year--;
  while (year < MAX_YEAR && ordinal({ year: year + 1, month: 1, day: 1 }) <= n) year++;
  let rest = n - ordinal({ year, month: 1, day: 1 });
  let month = 1;
  while (rest >= daysInMonth(year, month)) rest -= daysInMonth(year, month++);
  return { year, month, day: rest + 1 };
}

/** `d` moved by `days` days, kept within 1–9999. */
export function addDays(d: Day, days: number): Day {
  return fromOrdinal(Math.min(LAST, Math.max(0, ordinal(d) + days)))!;
}

/** The six weeks shown for a month, starting on `firstDay` (1 = Monday … 7 = Sunday). Days
 * outside 1–9999 are null. */
export function monthGrid(year: number, month: number, firstDay: number): (Day | null)[] {
  const first = { year, month, day: 1 };
  const start = ordinal(first) - ((weekday(first) - firstDay + 7) % 7);
  return Array.from({ length: 42 }, (_, i) => fromOrdinal(start + i));
}

/** What a key does to the cursor `d`; null when the key isn't the calendar's. Arrows a day
 * or a week, PageUp/PageDown a month (with Shift a year), Home/End the week's start and end. */
export function moved(d: Day, key: string, shift: boolean, firstDay: number): Day | null {
  switch (key) {
    case "ArrowLeft": return addDays(d, -1);
    case "ArrowRight": return addDays(d, 1);
    case "ArrowUp": return addDays(d, -7);
    case "ArrowDown": return addDays(d, 7);
    case "PageUp": return addMonths(d, shift ? -12 : -1);
    case "PageDown": return addMonths(d, shift ? 12 : 1);
    case "Home": return addDays(d, -((weekday(d) - firstDay + 7) % 7));
    case "End": return addDays(d, 6 - ((weekday(d) - firstDay + 7) % 7));
    default: return null;
  }
}

const pad = (n: number, width: number) => String(n).padStart(width, "0");
export const stored = (d: Day) => `${pad(d.year, 4)}-${pad(d.month, 2)}-${pad(d.day, 2)}`;
export const same = (a: Day | null, b: Day | null) => !!a && !!b && a.year === b.year && a.month === b.month && a.day === b.day;
