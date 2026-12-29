import { describe, expect, it } from "vitest";
import type { StoreItem } from "@/graphql/store";
import { addMany, due, orderLines, readPlaced, roomFor, shelf, underWay, withPlaced } from "./basket";

const latte = {
  id: "itm_1", name: "Latte", description: "", category: "Coffee", photoId: null, stock: 3,
  price: { amountMinor: "450", currency: "USD" },
  taxRate: { id: "txr_1", name: "Sales tax", percentPpm: 100_000 },
  options: [{ id: "opt_1", name: "Milk", one: true, required: false, choices: [{ id: "cho_1", name: "Oat", priceMinor: "50", soldOut: false }] }],
} as unknown as StoreItem;

describe("the basket", () => {
  const { products, tax, currency } = shelf({ items: [latte], taxInclusive: false });

  it("reads the store's items as the till does", () => {
    expect(currency).toBe("USD");
    expect(products[0]).toMatchObject({ id: "itm_1", price: 450, tax_rate: "txr_1", options: [{ kind: "one", choices: [{ price: 50, sold_out: false }] }] });
  });

  it("adds up choices and the tax on top", () => {
    const cart = addMany([], products[0], ["cho_1"], 2);
    expect(orderLines(cart)).toEqual([{ itemId: "itm_1", choices: ["cho_1"], quantity: 2 }]);
    expect(due(cart, tax)).toMatchObject({ total: 1100, added: [{ amount: 100 }] });
    expect(due(cart, { ...tax, inclusive: true })).toMatchObject({ total: 1000, added: [] });
  });

  it("offers no more than is left", () => {
    expect(roomFor(products[0], addMany([], products[0], [], 2))).toBe(1);
    expect(roomFor(products[0], addMany([], products[0], [], 3))).toBe(0);
    expect(roomFor({ ...products[0], stock: null }, [])).toBe(20);
  });
});

describe("orders placed from this browser", () => {
  const order = (code: string, at = 0) => ({ code, slug: "fern", number: "K47", at });

  it("survives anything that was saved", () => {
    expect([readPlaced(null), readPlaced("{"), readPlaced('{"a":1}'), readPlaced('[null,{"code":1}]')]).toEqual([[], [], [], []]);
  });

  it("keeps the latest, once each", () => {
    const all = Array.from({ length: 12 }, (_, i) => order(`c${i}`)).reduce(withPlaced, [] as ReturnType<typeof readPlaced>);
    expect(all).toHaveLength(8);
    expect(withPlaced(all, { ...order("c11"), paid: true }).filter(({ code }) => code === "c11")).toHaveLength(1);
  });

  it("offers the one under way at this shop", () => {
    const all = [{ ...order("done", 5), over: true }, { ...order("other", 5), slug: "else" }, order("mine", 5)];
    expect(underWay(all, "fern", 10)?.code).toBe("mine");
    expect(underWay(all, "fern", 5 + 21 * 3_600_000)).toBeNull();
  });
});
