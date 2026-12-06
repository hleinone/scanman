import { test } from "node:test";
import assert from "node:assert/strict";
import { displayed, monthName, parts, storedMonth, storedYear, typedDay } from "../src/lib/dates.ts";

test("a stored date taken apart", () => {
  assert.deepEqual(parts("1987-03-14"), { precision: "day", year: 1987, month: 3, day: 14 });
  assert.deepEqual(parts("2022-07"), { precision: "month", year: 2022, month: 7, day: 0 });
  assert.equal(parts("2001").precision, "year");
  assert.equal(parts("").precision, "none");
  assert.equal(parts("eilen").precision, "none");
  assert.equal(storedMonth(950, 3), "0950-03");
  assert.equal(storedYear(1950), "1950");
  assert.equal(typedDay("1987-03-14", "fi"), "14.3.1987");
  assert.equal(typedDay("1987-03-14", "en"), "Mar 14, 1987");
  assert.equal(typedDay("0050-03-14", "en"), "Mar 14, 50", "not 1950");
  assert.equal(typedDay("1987-03", "en"), "");
});

test("shown in the UI's language", () => {
  assert.equal(displayed("1987-03-14", "fi"), "14.3.1987");
  assert.equal(displayed("1987-03-14", "en"), "Mar 14, 1987");
  assert.equal(displayed("2022-07", "en"), "July 2022");
  assert.equal(monthName(7, "fi"), "heinäkuu");
  assert.equal(displayed("2001", "fi"), "2001");
});
