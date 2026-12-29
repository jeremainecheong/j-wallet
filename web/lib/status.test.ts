import { describe, expect, it } from "vitest";
import { atom, bars, duration, headline, type Incident, lasted, type Level, type Status, uptime, verdict } from "./status";

const now = Date.parse("2026-12-29T12:00:00Z");
const names = ["payments", "emails", "payouts", "topups"];
const status = (levels: Level[] = [], rest: Partial<Status> = {}): Status => ({
  stale: false,
  checked_at: "2026-12-29T11:59:30Z",
  components: names.map((name, index) => ({ name, level: levels[index] ?? "OPERATIONAL", since: null, days: [] })),
  open: [],
  past: [],
  ...rest,
});
const incident: Incident = {
  id: "11111111-1111-4111-8111-111111111111",
  kind: "INCIDENT",
  title: "Emails & receipts <late>",
  level: "DEGRADED",
  stage: "RESOLVED",
  components: ["emails"],
  automatic: false,
  starts_at: "2026-12-28T10:00:00Z",
  ends_at: null,
  resolved_at: "2026-12-28T11:30:00Z",
  updates: [
    { id: "b", stage: "RESOLVED", body: "Fixed.", at: "2026-12-28T11:30:00Z" },
    { id: "a", stage: "INVESTIGATING", body: "Looking.", at: "2026-12-28T10:00:00Z" },
  ],
};

describe("the verdict", () => {
  it("is fine only when a fresh check found it so", () => {
    expect(verdict(status(), now)).toBe("fine");
    for (const doubtful of [null, status([], { stale: true }), status([], { checked_at: null }), status([], { checked_at: "2026-12-29T11:54:00Z" })]) {
      expect(verdict(doubtful, now)).toBe("unknown");
      expect(headline(doubtful, now)).toBe("We cannot tell right now.");
    }
  });

  it("names what is wrong, the worst first", () => {
    expect(headline(status(["OPERATIONAL", "DEGRADED"]), now)).toBe("Emails: slow.");
    expect(headline(status(["OUTAGE", "DEGRADED", "OUTAGE"]), now)).toBe("Payments and Payouts: not working.");
    expect(headline(status(["DEGRADED", "DEGRADED", "DEGRADED"]), now)).toBe("3 parts of jwallet are slow.");
    expect(headline(status(["OUTAGE", "OUTAGE", "OUTAGE", "OUTAGE"]), now)).toBe("jwallet is down.");
    expect(headline(status(["OPERATIONAL", "OPERATIONAL", "MAINTENANCE"]), now)).toBe("Payouts: being worked on.");
  });
});

describe("history", () => {
  it("draws a bar for every day and says which were not measured", () => {
    const drawn = bars([["2026-12-28", 80_000, 1_200, 5_200], ["2026-12-29", 40_000, 0, 0]], now, 3);
    expect(drawn).toEqual([
      { day: "2026-12-27", level: "UNKNOWN", words: "Not measured" },
      { day: "2026-12-28", level: "OUTAGE", words: "Not working for 1 h 27 min, slow for 20 min" },
      { day: "2026-12-29", level: "OPERATIONAL", words: "No trouble" },
    ]);
  });

  it("never rounds up to a perfect record", () => {
    expect(uptime([])).toBeNull();
    expect(uptime([["d", 86_400, 500, 0]])).toBe("100%");
    expect(uptime([["d", 86_400 * 90, 0, 1]])).toBe("99.99%");
    expect(uptime([["d", 0, 0, 60]])).toBe("0.00%");
  });

  it("says how long things took", () => {
    expect([20, 300, 3_600, 5_400, 86_400 * 3].map(duration)).toEqual(["under a minute", "5 min", "1 h", "1 h 30 min", "3 days"]);
    expect(lasted(incident)).toBe("Lasted 1 h 30 min");
  });
});

it("writes a feed that is still XML with awkward titles", () => {
  const feed = atom(status([], { past: [incident] }), "https://shop.example/status");
  expect(feed).toContain("<title>Emails &#38; receipts &#60;late&#62;</title>");
  expect(feed).toContain("<updated>2026-12-28T11:30:00Z</updated>");
  expect(feed).toContain("2026-12-28 10:00 UTC. Looking into it: Looking.");
});
