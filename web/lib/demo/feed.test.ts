import { describe, expect, it } from "vitest";
import { roleAt, SOMEBODYS, type DemoEvent } from "./config";
import { concerns, headline, merge } from "./feed";

const event = (id: number, facts: Partial<DemoEvent> = {}): DemoEvent => ({
  id,
  kind: "payment",
  at: 0,
  buyer: "Maya Lindqvist",
  shop: "Northside Books",
  amount: 1599,
  ...facts,
});

describe("headline", () => {
  it("names people by their first name", () => {
    expect(headline(event(1), "merchant")).toBe("Maya paid Northside Books");
  });

  it("speaks to the visitor when the money is theirs", () => {
    const gift = event(1, { kind: "transfer", shop: undefined, to: "Ines Calder" });
    expect(headline(gift, "buyer")).toBe("Maya sent you money");
    expect(headline(gift, "operator")).toBe("Maya sent Ines money");
  });
});

describe("concerns", () => {
  it("is about the visitor's own shop or wallet", () => {
    expect(concerns(event(1), "merchant")).toBe(false);
    expect(concerns(event(1, { shop: "Fern & Field" }), "merchant")).toBe(true);
    expect(concerns(event(1), "buyer")).toBe(false);
    expect(concerns(event(1, { kind: "transfer", to: "Ines Calder" }), "buyer")).toBe(true);
    expect(concerns(event(1), "operator")).toBe(true);
  });
});

it("merges overlapping answers, newest first", () => {
  expect(merge([event(2), event(1)], [event(2), event(3)], 2).map((e) => e.id)).toEqual([3, 2]);
});

it("knows whose page is open", () => {
  const pages = ["/", "/demo", "/wallet", "/dashboard/payouts", "/disputes/1", "/terms", "/opsx"];
  expect(pages.map(roleAt)).toEqual([null, null, "buyer", "merchant", "operator", null, null]);
  expect(pages.map((page) => SOMEBODYS.test(page))).toEqual(pages.map((page) => roleAt(page) !== null));
});
