import { expect, it } from "vitest";
import { linesText, refundState } from "./sale";

it("names a sale by what was in it", () => {
  expect(linesText({ lines: [{ name: "Latte", quantity: 2 }, { name: "Bun", quantity: 1 }] })).toBe("2 × Latte, Bun");
});

it("says how much of it went back", () => {
  expect([0, 100, 900].map((refunded) => refundState({ refunded, total: 900 }))).toEqual([null, "part_refunded", "refunded"]);
});
