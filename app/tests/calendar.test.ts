import { test } from "node:test";
import assert from "node:assert/strict";
import { addDays, addMonths, fromOrdinal, monthGrid, moved, ordinal, stored, weekday } from "../src/lib/calendar.ts";

const d = (year: number, month: number, day: number) => ({ year, month, day });

test("weekdays and day numbers, old years included", () => {
  assert.equal(weekday(d(2026, 12, 6)), 7, "a Sunday");
  assert.equal(weekday(d(1917, 12, 6)), 4, "a Thursday");
  assert.equal(weekday(d(1, 1, 1)), 1, "proleptic Gregorian: a Monday");
  assert.equal(ordinal(d(1, 1, 1)), 0);
  for (const day of [d(1, 1, 1), d(99, 2, 28), d(1900, 3, 1), d(2000, 2, 29), d(9999, 12, 31)]) {
    assert.deepEqual(fromOrdinal(ordinal(day)), day);
  }
  assert.equal(fromOrdinal(-1), null);
});

test("moving by days and months stays in real dates and in 1–9999", () => {
  assert.deepEqual(addDays(d(2000, 2, 28), 1), d(2000, 2, 29));
  assert.deepEqual(addDays(d(1900, 2, 28), 1), d(1900, 3, 1));
  assert.deepEqual(addDays(d(1, 1, 3), -10), d(1, 1, 1));
  assert.deepEqual(addMonths(d(2001, 1, 31), 1), d(2001, 2, 28));
  assert.deepEqual(addMonths(d(1950, 6, 15), -120), d(1940, 6, 15));
  assert.deepEqual(addMonths(d(5, 3, 1), -120), d(1, 1, 1));
  assert.deepEqual(addMonths(d(9995, 3, 1), 120), d(9999, 12, 1));
});

test("a month's six weeks from the first weekday", () => {
  const monday = monthGrid(2026, 12, 1);
  assert.equal(monday.length, 42);
  assert.deepEqual(monday[0], d(2026, 11, 30), "December 2026 starts on a Tuesday");
  assert.deepEqual(monday[1], d(2026, 12, 1));
  assert.deepEqual(monthGrid(2026, 12, 7)[0], d(2026, 11, 29), "from Sunday");
  assert.equal(monthGrid(1, 1, 7)[0], null, "before year 1");
  assert.deepEqual(monthGrid(1, 1, 7)[1], d(1, 1, 1));
});

test("keys", () => {
  const day = d(1950, 6, 15); // a Thursday
  assert.equal(stored(moved(day, "ArrowUp", false, 1)!), "1950-06-08");
  assert.equal(stored(moved(day, "PageUp", false, 1)!), "1950-05-15");
  assert.equal(stored(moved(day, "PageDown", true, 1)!), "1951-06-15");
  assert.equal(stored(moved(day, "Home", false, 1)!), "1950-06-12");
  assert.equal(stored(moved(day, "End", false, 1)!), "1950-06-18");
  assert.equal(stored(moved(day, "End", false, 7)!), "1950-06-17", "weeks from Sunday");
  assert.equal(moved(day, "a", false, 1), null);
});
