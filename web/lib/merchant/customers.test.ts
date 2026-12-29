import { describe, expect, it } from "vitest";
import { audienceText, customerName, howOften, running, sumGroups, trouble, type Campaign } from "./customers";

const campaign = (changes: Partial<Campaign>): Campaign => ({
  id: "g-1", automatic: true, audience: "lapsed", after_visits: null, after_days: null, shows_reward: false, customer_id: null, title: "Hi", body: "Hi", payment_link_id: null, status: "on",
  sent: 0, came_back: 0, sales: { amount_minor: 0, currency: "USD" }, created_at: "2026-12-01T00:00:00Z", last_sent_at: null, ...changes,
});

describe("customers", () => {
  it("calls somebody by name only when they share it", () => {
    expect(customerName({ name: "Ana", email: "ana@post.example", code: "K7Q2AB" })).toBe("Ana");
    expect(customerName({ name: null, email: "ana@post.example", code: "K7Q2AB" })).toBe("ana@post.example");
    expect(customerName({ name: null, email: null, code: "K7Q2AB" })).toBe("Customer K7Q2AB");
  });

  it("says how often somebody comes", () => {
    const from = (visits: number, last_visit_at: string) => howOften({ visits, first_visit_at: "2026-12-01T09:00:00Z", last_visit_at });
    expect(from(1, "2026-12-01T09:00:00Z")).toBe("One visit");
    expect(from(5, "2026-12-25T09:00:00Z")).toBe("Every 6 days");
    expect(from(5, "2026-12-05T10:00:00Z")).toBe("Every day");
    expect(from(30, "2026-12-05T10:00:00Z")).toBe("Most days");
  });

  it("adds up groups that may be missing", () => {
    const groups = { regular: { count: 5, agreed: 3, reachable: 2 }, lapsed: { count: 4, agreed: 1, reachable: 1 } };
    expect(sumGroups(groups, "count")).toBe(9);
    expect(sumGroups(groups, "reachable", "lapsed")).toBe(1);
    expect(sumGroups(groups, "count", "new")).toBe(0);
  });

  it("finds what is on, and names who a message is for", () => {
    const on = campaign({ id: "g-2" });
    expect(running([campaign({ status: "done" }), on], "lapsed")).toBe(on);
    expect(running([on], "visits")).toBeNull();
    expect(audienceText({ audience: "visits", after_visits: 10, after_days: null })).toBe("After 10 visits");
    expect(audienceText({ audience: "first", after_visits: null, after_days: 5 })).toBe("5 days after a first visit");
  });

  it("catches web addresses and empty words before they are sent", () => {
    expect(trouble("Hi", "We open at 8.30.See you")).toBeNull();
    for (const body of ["visit evil.com", "EVIL.SG", "https://x", "www.shop", ""]) expect(trouble("Hi", body)).not.toBeNull();
    expect(trouble(" ", "Hello")).toBe("Give it a title.");
  });
});
