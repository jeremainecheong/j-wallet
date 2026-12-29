import { expect, it } from "vitest";
import { readOptions, suggestions, toDraft } from "./form";
import type { Option } from "./types";

const milk: Option = { id: "m", name: "Milk", kind: "one", choices: [{ id: "w", name: "Whole", price: 0, sold_out: false }, { id: "o", name: "Oat", price: 60, sold_out: true }] };
const drafts = toDraft([milk], "USD");
const read = (change: object, choice: object = {}) => readOptions(JSON.stringify([{ ...drafts[0], choices: [drafts[0].choices[0], { ...drafts[0].choices[1], ...choice }], ...change }]), "USD");

it("comes back as it was, ids included", () => {
  expect(drafts[0].choices.map(({ price }) => price)).toEqual(["", "0.60"]);
  expect(read({})).toEqual({ options: [milk] });
});

it("says what is missing in words", () => {
  expect(read({ name: " " })).toEqual({ error: "Give every option a name, like Size." });
  expect(read({}, { name: "" })).toEqual({ error: "Milk needs at least two choices." });
  expect(read({}, { price: "a bit" })).toEqual({ error: "Enter what Oat adds to the price, like 0.80, or leave it empty." });
  expect(read({ kind: "any" }, { name: "" })).toMatchObject({ options: [{ kind: "any" }] });
});

it("offers what the shop already uses, without its ids and never twice", () => {
  const offered = suggestions([[milk], [milk]], "USD", []);
  expect(offered.map(({ name }) => name)).toEqual(["Milk", "Size", "Extras"]);
  expect(offered[0].id).toBeUndefined();
  expect(offered[0].choices[1]).toMatchObject({ name: "Oat", price: "0.60" });
  expect(suggestions([[milk]], "USD", offered).length).toBe(0);
});
