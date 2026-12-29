import { describe, expect, it } from "vitest";
import { dayText, documentTitle, lineAmount, sums } from "./document";
import { sample } from "./sample";

describe("an invoice on paper", () => {
  it("adds tax under the lines, and says what was paid", () => {
    expect(sums(sample)).toEqual([
      { label: "Subtotal", amount: "$400.00" },
      { label: "Sales tax 8.25%", amount: "$33.00" },
      { label: "Total", amount: "$433.00", strong: true },
      { label: "Paid Jan 2, 2027, card", amount: "-$100.00" },
      { label: "Left to pay", amount: "$333.00", strong: true },
    ]);
  });

  it("names tax that is already in the prices after the total", () => {
    const rows = sums({ ...sample, taxInclusive: true, payments: [], paid: "0", deposit: "10000", refunded: "500" });
    expect(rows.map((row) => row.label)).toEqual(["Total", "Includes Sales tax 8.25%", "Deposit to pay first", "Refunded"]);
  });

  it("works out a line like the invoice does", () => {
    expect(lineAmount("16000", "2.5")).toBe("40000");
    expect(lineAmount("333", "0.5")).toBe("167");
    expect(lineAmount("100", "")).toBeNull();
    expect(lineAmount("100", "1.234")).toBeNull();
  });

  it("writes days the same everywhere", () => {
    expect(dayText("2027-01-31")).toBe("January 31, 2027");
    expect(documentTitle({ quote: true, number: null })).toBe("Quote");
  });
});
