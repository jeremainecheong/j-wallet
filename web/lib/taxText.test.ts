import { expect, it } from "vitest";
import { taxRows, taxText } from "./taxText";

const usd = (amountMinor: string) => ({ amountMinor, currency: "USD" });
const gst = { name: "GST", percentPpm: 90_000, amount: usd("33") };

it("says what tax is in a price", () => {
  expect(taxText({ taxes: [gst, { name: "Food tax", percentPpm: 20_000, amount: usd("10") }], taxNumber: null })).toBe("Includes $0.33 GST and $0.10 Food tax");
  expect(taxText({ taxes: [{ ...gst, amount: usd("0") }] })).toBeNull();
  expect(taxText({})).toBeNull();
});

it("lists it on a receipt, with the shop's number only when tax was charged", () => {
  expect(taxRows({ taxes: [gst], taxNumber: "M9-1" })).toEqual([
    ["Includes GST 9%", "$0.33"],
    ["Tax number", "M9-1"],
  ]);
  expect(taxRows({ taxes: [gst] }, true)).toEqual([["GST 9%", "$0.33"]]);
  expect(taxRows({ taxes: [], taxNumber: "M9-1" })).toEqual([]);
});
