import { expect, it } from "vitest";
import { mostTip, tipChoices } from "./tip";

it("offers round amounts on a coffee and percentages on a bigger bill", () => {
  expect(tipChoices(450)).toEqual([100, 200, 300].map((tip) => ({ label: null, tip })));
  expect(tipChoices(1995)).toEqual([
    { label: "10%", tip: 200 },
    { label: "15%", tip: 299 },
    { label: "20%", tip: 399 },
  ]);
});

it("never takes more than the sale itself, or $20 on a small one", () => {
  expect([mostTip(450), mostTip(9000)]).toEqual([2000, 9000]);
});
