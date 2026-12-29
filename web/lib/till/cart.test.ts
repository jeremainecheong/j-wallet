import { describe, expect, it } from "vitest";
import type { Product } from "@/lib/products/types";
import { NO_TAX, UNTAXED } from "@/lib/tax";
import { addAmount, addItem, changeQuantity, count, pressKey, priced, quantityOf, readSaved, reprice, saleRequest, total, type Cart } from "./cart";

const product = (id: string, name: string, price: number, options: Product["options"] = []): Product => ({ id, name, price, options, archived: false, description: "", category: "", stock: null, online: false, photo: null });
const latte = product("latte", "Latte", 450);
const bun = product("bun", "Bun", 350);
const tea = product("tea", "Tea", 300, [{ id: "x", name: "Extras", kind: "any", choices: [{ id: "oat", name: "Oat milk", price: 60, sold_out: false }] }]);
const cart = () => addItem(addItem(addItem([], latte), bun), latte);

describe("ringing up", () => {
  it("counts a second tap instead of adding a line", () => {
    expect(cart().map(({ name, quantity }) => [name, quantity])).toEqual([
      ["Latte", 2],
      ["Bun", 1],
    ]);
    expect([total(cart()), count(cart())]).toEqual([1250, 3]);
  });

  it("keeps typed amounts apart, and names them when nobody did", () => {
    const typed = addAmount(addAmount([], 900, " Mug ", "a"), 100, "", "b");
    expect(typed.map((line) => line.name)).toEqual(["Mug", "Counter sale"]);
    expect(addAmount(typed, 0, "x", "c")).toBe(typed);
  });

  it("drops a line at zero and stops at the limits", () => {
    expect(changeQuantity(cart(), "bun", -1).map((line) => line.key)).toEqual(["latte"]);
    const many: Cart = [{ key: "bun", item: "bun", name: "Bun", price: 350, quantity: 99 }];
    expect(addItem(many, bun)).toBe(many);
    expect(addAmount(many, 1_000_000, "", "x")).toBe(many);
  });

  it("takes on new prices and leaves out what is gone", () => {
    const now = reprice(addAmount(cart(), 900, "Mug", "m"), [{ ...latte, price: 500 }]);
    expect(now.map(({ name, price }) => [name, price])).toEqual([
      ["Latte", 500],
      ["Mug", 900],
    ]);
  });

  it("keeps a product chosen two ways apart, and drops what cannot be had that way any more", () => {
    const two = addItem(addItem(addItem([], tea), tea, ["oat"]), tea, ["oat"]);
    expect(two.map(({ detail, price, quantity }) => [detail, price, quantity])).toEqual([
      [undefined, 300, 1],
      ["Oat milk", 360, 2],
    ]);
    expect(quantityOf(two, "tea")).toBe(3);
    expect(saleRequest(two, NO_TAX).lines[1]).toEqual({ item: "tea", choices: ["oat"], quantity: 2 });
    expect(reprice(two, [{ ...tea, options: [] }]).length).toBe(1);
  });

  it("asks the server for items by id, and says what the customer was told", () => {
    expect(saleRequest(addAmount(addItem([], latte), 900, "Mug", "m"), NO_TAX)).toEqual({
      amount: 1350,
      lines: [
        { item: "latte", quantity: 1 },
        { name: "Mug", price: 900, quantity: 1 },
      ],
    });
  });

  it("tells the customer the price with tax, at each item's own rate", () => {
    const tax = { ...NO_TAX, rates: [{ id: "usual", name: "Sales tax", percent_ppm: 80_000 }], default_rate: "usual" };
    const now = reprice(addAmount(cart(), 900, "Mug", "m"), [latte, { ...bun, tax_rate: UNTAXED }]);
    // Two lattes and a mug are taxed, the bun is not.
    expect(priced(now, tax).taxes.map(({ amount }) => amount)).toEqual([144]);
    expect(saleRequest(now, tax).amount).toBe(2150 + 144);
    expect(saleRequest(now, { ...tax, inclusive: true }).amount).toBe(2150);
  });
});

it("types amounts from the right", () => {
  expect(["4", "5", "00", "back"].reduce(pressKey, 0)).toBe(450);
  expect(pressKey(999_999, "9")).toBe(999_999);
});

describe("what a reload finds", () => {
  it("is the cart and the open sale", () => {
    const saved = { cart: cart(), sale: null };
    expect(readSaved(JSON.stringify(saved))).toEqual(saved);
  });

  it.each([null, "", "{", "[]", '{"cart":1}'])("starts empty from %s", (text) => expect(readSaved(text)).toEqual({ cart: [], sale: null }));
});
