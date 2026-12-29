import { describe, expect, it } from "vitest";
import { dayRange, openHours } from "./day";

const hours = (sales: Record<number, number>) => Array.from({ length: 24 }, (_, hour) => sales[hour] ?? 0);

it("runs from midnight to midnight, across a month's end", () => {
  const { from, to } = dayRange(new Date(2026, 2, 1, 15, 30), 1);
  expect([new Date(from * 1000), new Date(to * 1000)]).toEqual([new Date(2026, 1, 28), new Date(2026, 2, 1)]);
});

describe("the hours drawn", () => {
  it("cover every sale", () => expect(openHours(hours({ 7: 5, 19: 5 }))).toMatchObject({ first: 7, hours: { length: 13 } }));
  it("make room around a short day", () => {
    const { first, hours: drawn } = openHours(hours({ 12: 500 }));
    expect(drawn).toHaveLength(9);
    expect(drawn[12 - first]).toBe(500);
  });
  it("stay inside the day", () => expect(openHours(hours({ 23: 5 })).first).toBe(15));
  it("show a working day before anything sold", () => expect(openHours(hours({})).first).toBe(9));
});
