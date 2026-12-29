import { expect, it } from "vitest";
import { protectionLine } from "./protection";

it("says how many payments were checked and stopped", () => {
  expect(protectionLine({ checked: 0, stopped: 0 }, "$0.00")).toMatch(/No payments/);
  expect(protectionLine({ checked: 1, stopped: 0 }, "$0.00")).toBe("We checked 1 payment, and none had to be stopped.");
  expect(protectionLine({ checked: 1240, stopped: 3 }, "$81.00")).toBe("Worth $81.00, out of 1,240 payments we checked.");
});
