import { describe, expect, it } from "vitest";
import { addDays, addMonths, daysIn, endOfMonth, isDay, rangeText, startOfQuarter } from "./days";
import { readPeriod, reportHref } from "./period";

const today = "2026-12-29";
const read = (query: Parameters<typeof readPeriod>[0]) => readPeriod(query, today);

describe("days", () => {
  it("adds days and months without a clock", () => {
    expect(addDays("2026-12-31", 1)).toBe("2027-01-01");
    expect(addDays("2028-02-28", 1)).toBe("2028-02-29");
    expect(addMonths("2026-03-31", -1)).toBe("2026-02-28");
    expect(addMonths("2026-01-15", -12)).toBe("2025-01-15");
    expect(endOfMonth("2028-02-03")).toBe("2028-02-29");
    expect(startOfQuarter("2026-06-30")).toBe("2026-04-01");
    expect(daysIn("2026-12-01", "2026-12-29")).toBe(29);
  });

  it("knows a day from other text", () => {
    expect(["2026-12-29", "2026-02-30", "29/12/2026", "", undefined].map(isDay)).toEqual([true, false, false, false, false]);
  });

  it("writes a stretch of days short", () => {
    expect(rangeText("2026-12-01", "2026-12-29", today)).toBe("Dec 1 to 29");
    expect(rangeText("2026-11-30", "2026-12-29", today)).toBe("Nov 30 to Dec 29");
    expect(rangeText("2026-12-29", "2026-12-29", today)).toBe("Dec 29");
    expect(rangeText("2025-12-01", "2025-12-31", today)).toBe("Dec 1 to 31, 2025");
    expect(rangeText("2025-12-30", "2026-01-02", today)).toBe("Dec 30, 2025 to Jan 2, 2026");
  });
});

describe("readPeriod", () => {
  it("shows the last 30 days next to the 30 before, unless asked", () => {
    expect(read({})).toMatchObject({ id: "30d", from: "2026-11-30", to: today, against: { from: "2026-10-31", to: "2026-11-29" } });
    expect(read({ period: "nonsense" }).id).toBe("30d");
  });

  it("compares a few days with the same weekdays, and says so", () => {
    expect(read({ period: "today" })).toMatchObject({ against: { from: "2026-12-22", to: "2026-12-22" }, than: "the Tuesday before" });
    expect(read({ period: "custom", from: "2026-12-26", to: "2026-12-27" }).against).toEqual({ from: "2026-12-19", to: "2026-12-20" });
  });

  it("compares months with whole months; the report stops at the same day itself", () => {
    expect(read({ period: "month" })).toMatchObject({ from: "2026-12-01", to: today, against: { from: "2026-11-01", to: "2026-11-30" }, than: "the month before" });
    expect(read({ period: "last-month" })).toMatchObject({ from: "2026-11-01", to: "2026-11-30", against: { from: "2026-10-01", to: "2026-10-31" } });
    expect(read({ period: "last-quarter" })).toMatchObject({ from: "2026-07-01", to: "2026-09-30", against: { from: "2026-04-01", to: "2026-06-30" } });
    expect(read({ period: "last-year" })).toMatchObject({ from: "2025-01-01", to: "2025-12-31", against: { from: "2024-01-01", to: "2024-12-31" } });
  });

  it("compares with a year earlier, on the same weekday for a few days", () => {
    expect(read({ period: "today", compare: "year" }).against).toEqual({ from: "2025-12-30", to: "2025-12-30" });
    expect(read({ period: "month", compare: "year" }).against).toEqual({ from: "2025-12-01", to: "2025-12-31" });
    expect(read({ period: "last-month", compare: "year" }).against).toEqual({ from: "2025-11-01", to: "2025-11-30" });
    expect(read({ compare: "none" }).against).toBeNull();
  });

  it("puts chosen days in order, inside what can be asked", () => {
    expect(read({ period: "custom", from: "2026-12-20", to: "2026-12-01" })).toMatchObject({ from: "2026-12-01", to: "2026-12-20" });
    expect(read({ period: "custom", from: "2026-12-20", to: "2027-02-01" }).to).toBe(today);
    expect(read({ period: "custom", from: "2001-01-01", to: today }).from).toBe("2023-12-26");
    expect(read({ period: "custom", from: "2027-01-01", to: "2027-01-02" }).id).toBe("30d");
  });
});

it("leaves what is usual out of the address", () => {
  expect(reportHref({ period: "30d", compare: "before", location: undefined })).toBe("/dashboard/reports");
  expect(reportHref({ period: "month", channel: "TILL" })).toBe("/dashboard/reports?period=month&channel=TILL");
});
