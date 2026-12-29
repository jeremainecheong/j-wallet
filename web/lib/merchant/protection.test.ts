import { expect, it } from "vitest";
import { protectionLine } from "./protection";

it("says how many payments were checked and stopped", () => {
  expect(protectionLine({ checked: 0, stopped: 0 })).toMatch(/No payments/);
  expect(protectionLine({ checked: 1, stopped: 0 })).toBe("1 payment checked in 30 days, and nothing had to be stopped.");
  expect(protectionLine({ checked: 1240, stopped: 3 })).toBe("1,240 payments checked in 30 days, 3 of them stopped.");
});
