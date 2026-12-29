import { describe, expect, it } from "vitest";
import { choose, detailOf, fewLeft, fits, lineKey, priceWith, sections, soldOut, startingChoices } from "./choices";
import type { Option } from "./types";

const choice = (id: string, price = 0, sold_out = false) => ({ id, name: id, price, sold_out });
const size: Option = { id: "size", name: "Size", kind: "one", choices: [choice("small", 0, true), choice("medium", 40), choice("large", 80)] };
const extras: Option = { id: "extras", name: "Extras", kind: "any", choices: [choice("oat", 60), choice("shot", 90)] };
const coffee = { price: 400, options: [size, extras], stock: null };

describe("choosing", () => {
  it("starts with the first of what must be chosen that is not sold out", () => expect(startingChoices(coffee)).toEqual(["medium"]));

  it("swaps one choice for another, and adds or drops extras", () => {
    const large = choose(size, ["medium", "oat"], "large");
    expect(large).toEqual(["oat", "large"]);
    expect(choose(extras, large, "shot")).toEqual(["oat", "large", "shot"]);
    expect(choose(extras, large, "oat")).toEqual(["large"]);
  });

  it("adds up in the shop's order", () => {
    expect(priceWith(coffee, ["shot", "large"])).toBe(570);
    expect(detailOf(coffee, ["shot", "large"])).toBe("large, shot");
  });

  it("knows what is no longer sold that way", () => {
    expect(fits(coffee, ["large", "oat"])).toBe(true);
    for (const wrong of [[], ["small"], ["medium", "large"], ["large", "gone"]]) expect(fits(coffee, wrong)).toBe(false);
  });

  it("is one line however it was tapped", () => expect(lineKey("a", ["y", "x"])).toBe(lineKey("a", ["x", "y"])));
});

it("is sold out when none are left, or nothing that must be chosen", () => {
  expect(soldOut(coffee)).toBe(false);
  expect(soldOut({ ...coffee, stock: 0 })).toBe(true);
  expect(soldOut({ ...coffee, options: [{ ...size, choices: [choice("small", 0, true)] }] })).toBe(true);
  expect([1, 5, 6, 0, null].map((stock) => fewLeft({ stock }))).toEqual([true, true, false, false, false]);
});

it("groups products under their headings, those without one first", () => {
  const named = ["Bakes", "", "Coffee", "Bakes"].map((category, id) => ({ category, id }));
  expect(sections(named).map(({ name, products }) => [name, products.map(({ id }) => id)])).toEqual([
    ["", [1]],
    ["Bakes", [0, 3]],
    ["Coffee", [2]],
  ]);
});
