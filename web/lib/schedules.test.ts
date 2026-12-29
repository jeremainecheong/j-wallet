import { describe, expect, it } from "vitest";
import type { Schedule } from "@/graphql/schedules";
import { dayAfter, leaving, nextDay, rhythm } from "./schedules";

const now = new Date(2027, 0, 1, 22);
const plan = (over: Partial<Schedule>): Schedule => ({
  id: "s", amount: { amountMinor: "1000", currency: "USD" }, note: null, every: "WEEK", firstOn: "2027-01-01", nextOn: "2027-01-01", untilOn: null,
  paused: false, misses: 0, missedWhy: null, toEmail: null, toBuyerId: null, potId: null, potName: null, ...over,
});

describe("planned payments", () => {
  it("says how often", () => {
    expect(rhythm("WEEK", "2027-01-01")).toBe("Every Friday");
    expect(rhythm("FORTNIGHT", "2027-01-01")).toBe("Every other Friday");
    expect(["2027-01-01", "2027-01-02", "2027-01-03", "2027-01-11", "2027-01-22"].map((day) => rhythm("MONTH", day))).toEqual(
      ["1st", "2nd", "3rd", "11th", "22nd"].map((day) => `On the ${day} of every month`),
    );
    expect(rhythm("MONTH", "2027-01-31")).toBe("Every month, on the 31st or the last day");
    expect(rhythm("ONCE", "2027-01-04", now)).toBe("Once, on Mon, Jan 4");
  });

  it("names the next day where the reader is", () => {
    expect(["2026-12-31", "2027-01-01", "2027-01-02", "2027-01-09"].map((day) => nextDay(day, now))).toEqual(["Today", "Today", "Tomorrow", "Sat, Jan 9"]);
    expect(dayAfter("2027-02-27", 2)).toBe("2027-03-01");
  });

  it("adds up what leaves in the next 30 days", () => {
    const total = (...plans: Partial<Schedule>[]) => leaving(plans.map(plan), "USD", now).amountMinor;
    expect(total({})).toBe("5000"); // 1, 8, 15, 22 and 29 January
    expect(total({ untilOn: "2027-01-10" })).toBe("2000");
    expect(total({ every: "FORTNIGHT" })).toBe("3000");
    expect(total({ every: "MONTH", firstOn: "2026-10-31", nextOn: "2027-01-31" })).toBe("1000");
    expect(total({ every: "ONCE", nextOn: "2027-03-01" }, { paused: true })).toBe("0");
  });
});
