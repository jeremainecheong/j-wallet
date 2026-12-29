import { expect, it } from "vitest";
import { linesText, refundState, rewardText } from "./sale";

it("names a sale by what was in it", () => {
  expect(linesText({ lines: [{ name: "Latte", quantity: 2 }, { name: "Bun", quantity: 1 }] })).toBe("2 × Latte, Bun");
});

it("says how much of it went back", () => {
  expect([0, 100, 900].map((refunded) => refundState({ refunded, total: 900 }))).toEqual([null, "part_refunded", "refunded"]);
});

it("tells the till what rewards did", () => {
  const said = (used: number, earned = 0, stamps = 0) => rewardText({ reward: { used, earned, stamps }, total: 900, currency: "usd" });
  expect(rewardText({ reward: null, total: 900, currency: "usd" })).toBeNull();
  expect([said(0), said(900), said(600, 0, 1), said(0, 0, 1), said(0, 600, 1), said(0, 45)]).toEqual([
    null,
    "Their reward covered all of it.",
    "$6.00 of it was their reward. They paid $3.00.",
    "They earned a stamp.",
    "Their card is full, so their next visit is on you.",
    "They got $0.45 back to spend here.",
  ]);
});
