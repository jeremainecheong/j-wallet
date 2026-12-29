import { describe, expect, it } from "vitest";
import type { AskShare, MoneyAsk } from "@/graphql/requests";
import { askProgress, splitEvenly, sum, takeEmails } from "./split";

const n = (amounts: bigint[]) => amounts.map(Number);

describe("splitEvenly", () => {
  it("gives the odd cents to whoever asks", () => {
    const { own, shares } = splitEvenly(BigInt(10_000), 2, true);
    expect([Number(own), n(shares)]).toEqual([3334, [3333, 3333]]);
  });

  it("spreads the odd cents when the asker is not part of it", () => {
    const { own, shares } = splitEvenly(BigInt(1_001), 3, false);
    expect([Number(own), n(shares)]).toEqual([0, [334, 334, 333]]);
  });

  it("always adds up to the bill", () => {
    for (let total = 1; total < 500; total += 7) {
      for (let people = 1; people <= 20; people++) {
        for (const withMe of [true, false]) {
          const { own, shares } = splitEvenly(BigInt(total), people, withMe);
          expect(own + sum(shares)).toBe(BigInt(total));
          expect(Math.max(...n(shares)) - Math.min(...n(shares))).toBeLessThanOrEqual(1);
        }
      }
    }
  });
});

describe("takeEmails", () => {
  it("reads a pasted list and leaves what is not an address", () => {
    expect(takeEmails("Maya <Maya@post.example>, theo@post.example; theo@post.example pri")).toEqual({
      emails: ["maya@post.example", "theo@post.example"],
      rest: "Maya pri",
    });
  });
});

describe("askProgress", () => {
  it("leaves out people who said no", () => {
    const share = (status: AskShare["status"]): AskShare => ({
      id: status,
      email: "a@b.co",
      amount: { amountMinor: "500", currency: "USD" },
      status,
      expiresAt: "",
      resolvedAt: null,
      remindFrom: null,
    });
    const ask = { total: { amountMinor: "2500", currency: "USD" }, shares: (["PAID", "SETTLED", "OPEN", "DECLINED", "EXPIRED"] as const).map(share) };
    expect(askProgress(ask as unknown as MoneyAsk)).toMatchObject({ people: 3, paidPeople: 2, waiting: 1, paid: { amountMinor: "1000" }, owed: { amountMinor: "500" } });
  });
});
