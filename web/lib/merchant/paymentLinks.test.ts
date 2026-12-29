import { describe, expect, it } from "vitest";
import type { PaymentLink } from "./api";
import { collectedByLinks, linkState, priceText, publicUrl } from "./paymentLinks";

const link = (over: Partial<PaymentLink> = {}): PaymentLink => ({
  id: "l1",
  url: "http://localhost:3000/pay/k7m2xq9rtb",
  active: true,
  title: "Latte art class",
  description: "",
  pricing: "fixed",
  amount: 6500,
  minimum: null,
  suggested: null,
  currency: "usd",
  quantity: null,
  remaining: null,
  sales: 3,
  amount_collected: 19500,
  return_url: null,
  created: 0,
  ...over,
});

it("says whether a link sells", () => {
  expect(linkState(link())).toBe("selling");
  expect(linkState(link({ quantity: 3, remaining: 0 }))).toBe("sold_out");
  expect(linkState(link({ active: false, remaining: 0 }))).toBe("off");
});

it("writes the price", () => {
  expect(priceText(link())).toBe("$65.00");
  expect(priceText(link({ pricing: "open", amount: null, minimum: 100 }))).toBe("Buyer chooses, from $1.00");
});

it("uses the address people reach the site at", () => {
  expect(publicUrl(link(), "https://pay.example.com")).toBe("https://pay.example.com/pay/k7m2xq9rtb");
});

describe("collectedByLinks", () => {
  it("adds up the main currency and ranks what sold", () => {
    const tips = link({ id: "l2", title: "Tips", sales: 40, amount_collected: 20000 });
    const total = collectedByLinks([link(), tips, link({ id: "l3", sales: 0, amount_collected: 0 }), link({ id: "l4", currency: "eur", amount_collected: 10 })]);
    expect(total).toMatchObject({ currency: "usd", minor: 39500, sales: 43, otherCurrencies: true });
    expect(total.ranked.map(({ id }) => id)).toEqual(["l2", "l1"]);
  });

  it("starts from nothing", () => {
    expect(collectedByLinks([])).toMatchObject({ minor: 0, sales: 0, ranked: [] });
  });
});
