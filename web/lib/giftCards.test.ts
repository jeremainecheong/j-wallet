import { describe, expect, it } from "vitest";
import type { GiftCard } from "@/graphql/giftCards";
import { giftAmount, giftNote, inFours, usualAmounts } from "./giftCards";

const usd = (minor: number) => ({ amountMinor: String(minor), currency: "USD" });
const shop = { least: usd(500), most: usd(50_000) };

describe("gift cards", () => {
  it("offers the usual amounts a shop takes", () => {
    expect(usualAmounts(shop).map(({ amountMinor }) => amountMinor)).toEqual(["2500", "5000", "10000"]);
    expect(usualAmounts({ ...shop, most: usd(6_000) })).toHaveLength(2);
  });

  it("takes any amount between the least and the most", () => {
    expect(giftAmount("12.50", shop)).toEqual({ amount: usd(1_250) });
    expect(giftAmount("500", shop)).toEqual({ amount: usd(50_000) });
    for (const wrong of ["", "4.99", "500.01", "ten"]) expect(giftAmount(wrong, shop)).toEqual({ problem: "Choose an amount from $5 to $500." });
  });

  it("sets a code in fours", () => expect(inFours("abcd2345efgh6789")).toBe("abcd 2345 efgh 6789"));

  it("says what is left and where", () => {
    const card: GiftCard = { code: "x", merchantName: "Fern & Field", value: usd(5_000), left: usd(5_000), state: "READY", yours: false, fromName: "", toName: "", message: "" };
    expect(giftNote(card)).toBe("To spend at Fern & Field, all at once or bit by bit");
    expect(giftNote({ ...card, left: usd(1_250) })).toBe("Left of $50.00, to spend at Fern & Field");
    expect(giftNote({ ...card, left: null, state: "SAVED" })).toContain("in someone’s wallet");
  });
});
