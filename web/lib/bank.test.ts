import { describe, expect, it } from "vitest";
import type { BankFunding } from "@/graphql/bank";
import type { ActivityEntry } from "@/graphql/wallet";
import { dayInWords, sendable, split, suggestsBank } from "./bank";

const usd = (minor: number) => ({ amountMinor: String(minor), currency: "USD" });
const bank = (over: Partial<BankFunding> = {}): BankFunding => ({
  accounts: [],
  arrivesOn: "2027-01-05",
  incoming: [],
  unpaid: [],
  held: usd(0),
  owed: usd(0),
  autoTopUp: null,
  ...over,
});

describe("dayInWords", () => {
  it("names the calendar day whatever the reader's time zone", () => {
    expect(dayInWords("2027-01-05", new Date(2026, 11, 29))).toBe("Tue, Jan 5");
  });
});

describe("split", () => {
  it("gives what the limit allows now and the rest later", () => {
    expect(split(usd(20_000), usd(6_000))).toEqual({ now: usd(6_000), later: usd(14_000) });
    expect(split(usd(5_000), usd(6_000))).toEqual({ now: usd(5_000), later: usd(0) });
  });
});

describe("sendable", () => {
  it("leaves out money the bank has not paid and money that is owed", () => {
    expect(sendable(usd(10_000), bank({ held: usd(6_000) }))).toEqual(usd(4_000));
    expect(sendable(usd(1_000), bank({ held: usd(6_000) }))).toEqual(usd(0));
    expect(sendable(usd(1_000), null)).toEqual(usd(1_000));
  });
});

describe("suggestsBank", () => {
  const card = [{ kind: "CARD_TOP_UP" } as ActivityEntry];
  it("speaks only to someone who used a card and has no bank", () => {
    expect(suggestsBank(card, bank())).toBe(true);
    expect(suggestsBank([], bank())).toBe(false);
    expect(suggestsBank(card, bank({ accounts: [{} as never] }))).toBe(false);
    expect(suggestsBank(card, bank({ owed: usd(100) }))).toBe(false);
    expect(suggestsBank(null, null)).toBe(false);
  });
});
