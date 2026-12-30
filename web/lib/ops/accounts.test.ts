import { expect, it } from "vitest";
import { accountOwner, accountPlace, journalName, moved } from "./accounts";

const account = (ownerType: string, purpose: string, ownerName: string | null = null) => ({ ownerType, purpose, ownerName });

it("says whose account it is, by name when a shop owns it", () => {
  expect(accountOwner(account("merchant", "pending", "Fern & Field"))).toBe("Fern & Field");
  expect(accountOwner(account("wallet", "available"))).toBe("Customer");
  expect(accountOwner(account("platform", "fee_revenue"))).toBe("jwallet");
});

it("puts places and entries in words, and new ones as they are called", () => {
  expect(accountPlace(account("platform", "fee_revenue"))).toBe("Our fee");
  expect(accountPlace(account("platform", "other_cluster"))).toBe("Other cluster");
  expect([journalName("card_capture"), journalName("pot_round_up")]).toEqual(["Paid by card", "Pot round up"]);
});

it("adds up what arrived", () => {
  expect(moved([{ amountMinor: "-2850" }, { amountMinor: "2700" }, { amountMinor: "150" }])).toBe(BigInt(2850));
});
