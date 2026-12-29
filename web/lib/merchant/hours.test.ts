import { describe, expect, it } from "vitest";
import { duration, forgotten, fromField, hoursCsv, period, periodName, toField, type Shift } from "./hours";

const unix = (...at: [number, number, number, number?, number?, number?]) => new Date(...at).getTime() / 1000;

describe("a pay period", () => {
  it("is a week from its Monday, also on a Sunday", () => {
    expect(period(new Date(2026, 11, 27, 23), "week", 0)).toEqual({ from: unix(2026, 11, 21), to: unix(2026, 11, 28) });
    expect(period(new Date(2026, 11, 28, 1), "week", 1)).toEqual({ from: unix(2026, 11, 21), to: unix(2026, 11, 28) });
  });
  it("is a whole month, across the year's end", () => {
    expect(period(new Date(2027, 0, 31), "month", 1)).toEqual({ from: unix(2026, 11, 1), to: unix(2027, 0, 1) });
  });
  it("has a name", () => {
    expect(periodName(period(new Date(2026, 11, 29), "week", 0), "week")).toBe("Dec 28 to Jan 3");
    expect(periodName(period(new Date(2026, 11, 29), "month", 0), "month")).toBe("December 2026");
  });
});

it("says how long in hours and minutes", () => expect([59, 60, 3600, 27_150].map(duration)).toEqual(["0 min", "1 min", "1 h", "7 h 32 min"]));

it("notices a shift nobody ended", () => {
  const shift: Shift = { id: "s", staff: "p", name: "Wren", location: null, started: 0, ended: null, changed: false };
  expect([forgotten(shift, 13 * 3600), forgotten(shift, 15 * 3600), forgotten({ ...shift, ended: 5 }, 15 * 3600)]).toEqual([false, true, false]);
});

it("keeps the seconds of a time nobody changed", () => {
  const at = unix(2026, 11, 29, 9, 5, 34);
  expect(toField(at)).toBe("2026-12-29T09:05");
  expect(fromField("2026-12-29T09:05", at)).toBe(at);
  expect(fromField("2026-12-29T09:06", at)).toBe(unix(2026, 11, 29, 9, 6));
  expect([fromField(""), fromField("soon")]).toEqual([null, null]);
});

it("writes a sheet for the payroll, safe to open", () => {
  const person = { staff: "p", name: "=Wren", sales: 2, amount: 900, refunded: 0, tips: 100, tips_due: 50, currency: "usd", seconds: 5400, working: false };
  expect(hoursCsv([person]).split("\r\n")[1]).toBe("'=Wren,1.50,2,9.00,0.00,1.00,0.50,USD");
});
