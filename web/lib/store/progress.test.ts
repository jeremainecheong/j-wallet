import { describe, expect, it } from "vitest";
import { askAgainMs, headline, over, paid, stepsDone } from "./progress";

const NOW = "2027-01-06T15:00:00Z";
const order = (part: object = {}) => ({ state: "NEW", readyBy: "2027-01-06T15:12:00Z", readyAt: null, closedAt: null, cancelledBy: null, merchantName: "Fern & Field", timeZone: "America/New_York", ...part }) as Parameters<typeof headline>[0];

describe("how far an order is", () => {
  it("counts the steps", () => {
    expect(["UNPAID", "NEW", "PREPARING", "READY", "COLLECTED"].map((state) => stepsDone({ state } as never))).toEqual([0, 1, 2, 3, 3]);
  });

  it("says when, without promising a time that passed", () => {
    expect(headline(order(), NOW).text).toBe("In about 12 minutes, at 10:12 AM.");
    expect(headline(order({ readyBy: NOW }), NOW).text).toBe("Any moment now.");
    expect(headline(order({ readyBy: "2027-01-07T15:00:00Z" }), NOW).text).toBe("For tomorrow, 10:00 AM.");
  });

  it("says who cancelled only when the shop did", () => {
    expect(headline(order({ state: "CANCELLED", cancelledBy: "SHOP" }), NOW).text).toContain("could not make it");
    expect(headline(order({ state: "CANCELLED", cancelledBy: "BUYER" }), NOW).text).not.toContain("could not");
  });

  it("asks again often while it matters, and stops when it is over", () => {
    expect(askAgainMs(order({ state: "PAYING" }), NOW)).toBe(2500);
    expect(askAgainMs(order(), NOW)).toBe(5000);
    expect(askAgainMs(order({ readyBy: "2027-01-07T15:00:00Z" }), NOW)).toBe(30_000);
    expect(askAgainMs(order({ state: "COLLECTED" }), NOW)).toBeNull();
    expect([paid({ state: "EXPIRED" } as never), over({ state: "EXPIRED" } as never)]).toEqual([false, true]);
  });
});
