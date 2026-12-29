import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { parsePercent, percent, quote, rateFor, UNTAXED } from "./tax";

type Example = { why: string; inclusive: boolean; lines: [number, number | null][]; due: number[]; tax: number[] };
// The service that charges the money is held to the same examples.
const examples = JSON.parse(readFileSync(`${__dirname}/../../ruby/core/packs/tax/spec/fixtures/tax_quotes.json`, "utf8")) as Example[];

describe("the tax on a sale", () => {
  it.each(examples)("$why", ({ inclusive, lines, due, tax }) => {
    const rates = new Map(lines.map(([, ppm]) => [ppm, ppm === null ? null : { id: String(ppm), name: "Tax", percent_ppm: ppm }]));
    const result = quote(
      lines.map(([amount, ppm]) => ({ amount, rate: rates.get(ppm)! })),
      inclusive,
    );
    expect([result.due, result.tax]).toEqual([due, tax]);
    expect(result.taxes.reduce((sum, { amount }) => sum + amount, 0)).toBe(tax.reduce((sum, amount) => sum + amount, 0));
  });

  it("uses the shop's usual rate unless something else was chosen", () => {
    const rates = [
      { id: "usual", name: "GST", percent_ppm: 90_000 },
      { id: "food", name: "Food", percent_ppm: 20_000 },
    ];
    const settings = { rates, default_rate: "usual", inclusive: true, number: "" };
    expect([null, "food", "gone", UNTAXED].map((id) => rateFor(settings, id)?.name)).toEqual(["GST", "Food", "GST", undefined]);
  });

  it("reads and writes rates", () => {
    expect(["8.875", "9", "20 %", "0", "50"].map(parsePercent)).toEqual([88_750, 90_000, 200_000, 0, 500_000]);
    expect(["", "abc", "-1", "51", "8.87501", "1e1"].map(parsePercent)).toEqual(Array(6).fill(null));
    expect([88_750, 90_000, 0].map(percent)).toEqual(["8.875%", "9%", "0%"]);
  });
});
