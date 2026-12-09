// The document's date in its stored form ("1987-03-14", "2022-07", "2001" or ""), taken
// apart for the Details sheet's fields and shown in the UI's language. Reading what's typed
// and changing the precision are the application's (`api.dateFromTyped`,
// `api.dateWithPrecision`).

export interface DateParts { precision: "day" | "month" | "year" | "none"; year: number; month: number; day: number }

export function parts(stored: string): DateParts {
  const m = /^(\d{1,4})(?:-(\d{2})(?:-(\d{2}))?)?$/.exec(stored.trim());
  if (!m) return { precision: "none", year: 0, month: 0, day: 0 };
  const [year, month, day] = [parseInt(m[1], 10), m[2] ? parseInt(m[2], 10) : 0, m[3] ? parseInt(m[3], 10) : 0];
  return { precision: day ? "day" : month ? "month" : "year", year, month, day };
}

const pad = (n: number, width: number) => String(n).padStart(width, "0");

/** The stored form of a month or a year. */
export function storedMonth(year: number, month: number): string { return `${pad(year, 4)}-${pad(month, 2)}`; }
export function storedYear(year: number): string { return pad(year, 4); }

/** As typed in the day field, as `displayed` shows it: "14.3.1987" in Finnish, "Mar 14, 1987"
 * in English, "14 mars 1987" in French (`api.dateFromTyped` reads each, in any UI language). */
export function typedDay(stored: string, locale: string): string {
  return parts(stored).precision === "day" ? displayed(stored, locale) : "";
}

/** A UTC noon on a day, years 1–99 included (Date.UTC reads those as 1900–1999). */
function utc(year: number, month: number, day: number): Date {
  const date = new Date(Date.UTC(2000, month - 1, day, 12));
  date.setUTCFullYear(year);
  return date;
}

/** Month `month`'s (1–12) name standing alone in `locale`'s language ("heinäkuu", "July"). */
export function monthName(month: number, locale: string): string {
  return new Intl.DateTimeFormat(locale, { month: "long", timeZone: "UTC" }).format(new Date(Date.UTC(2001, month - 1, 15)));
}

/** As shown: a day in Finnish as "14.3.1987", otherwise the locale's medium form; a month by
 * its name and year; a year as it is. */
export function displayed(stored: string, locale: string): string {
  const p = parts(stored);
  switch (p.precision) {
    case "none": return "";
    case "year": return String(p.year);
    case "month": return `${monthName(p.month, locale)} ${p.year}`;
    case "day":
      if (locale.split("-")[0] === "fi") return `${p.day}.${p.month}.${p.year}`;
      return new Intl.DateTimeFormat(locale, { dateStyle: "medium", timeZone: "UTC" })
        .format(utc(p.year, p.month, p.day));
  }
}
