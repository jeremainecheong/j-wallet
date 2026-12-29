import { describe, expect, it } from "vitest";
import { filled, moveTitle, standing, toGo, weekly } from "./savings";

const usd = (amountMinor: number) => ({ amountMinor: String(amountMinor), currency: "USD" });
const now = new Date(2027, 0, 1, 22);
const pot = (balance: number, goal: number | null, targetOn: string | null = null) => ({ balance: usd(balance), goal: goal === null ? null : usd(goal), targetOn });

describe("pots", () => {
  it("measures a pot against its goal, never past full", () => {
    expect([filled(pot(2_500, 10_000)), filled(pot(20_000, 10_000)), filled(pot(500, null))]).toEqual([25, 100, null]);
    expect([toGo(pot(2_500, 10_000)), toGo(pot(20_000, 10_000))]).toEqual([usd(7_500), usd(0)]);
  });

  it("spreads what is left over whole weeks, rounding up so the last one is never short", () => {
    const each = weekly(pot(0, 10_000, "2027-01-24"), now); // 23 days: 3 weeks
    expect(each).toEqual(usd(3_334));
    expect(3 * Number(each!.amountMinor)).toBeGreaterThanOrEqual(10_000);
    expect(weekly(pot(0, 10_000, "2027-01-08"), now)).toBeNull();
    expect(weekly(pot(10_000, 10_000, "2027-06-01"), now)).toBeNull();
  });

  it("says where a pot stands", () => {
    expect(standing(pot(0, null), now)).toBe("Empty for now");
    expect(standing(pot(5, null), now)).toBe("No goal set");
    expect(standing(pot(10_000, 10_000), now)).toBe("Goal reached");
    expect(standing(pot(2_500, 10_000), now)).toBe("$75.00 to go");
    expect(standing(pot(0, 10_000, "2027-01-24"), now)).toBe("$33.34 a week gets you there by Sun, Jan 24");
    expect(standing(pot(0, 10_000, "2027-01-05"), now)).toBe("$100.00 to go by Tue, Jan 5");
    expect(standing(pot(0, 10_000, "2026-12-20"), now)).toBe("$100.00 to go. You aimed for Sun, Dec 20");
  });

  it("names what happened to a pot", () => {
    const move = (kind: Parameters<typeof moveTitle>[0]["kind"], amount: number, purchases: number | null = null) => moveTitle({ kind, amount: usd(amount), purchases });
    expect([move("BY_HAND", 5), move("BY_HAND", -5), move("ROUND_UP", 5, 1), move("ROUND_UP", 5, 4), move("CLOSING", -5)]).toEqual([
      "Put in",
      "Taken out",
      "Round-ups from 1 purchase",
      "Round-ups from 4 purchases",
      "Pot closed",
    ]);
  });
});
