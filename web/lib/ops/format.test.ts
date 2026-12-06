import { expect, test } from "vitest";
import { formatAge, formatMoney, formatTime, humanize, isUuid, minorToDecimal } from "./format";

test("ops format: minor units become exact decimals per currency", () => {
  expect(minorToDecimal("123456", "USD")).toBe("1234.56");
  expect(minorToDecimal("-5", "USD")).toBe("-0.05");
  expect(minorToDecimal("5000", "JPY")).toBe("5000");
  expect(minorToDecimal("1234", "KWD")).toBe("1.234");
  // Beyond Number.MAX_SAFE_INTEGER: no float rounding.
  expect(minorToDecimal("9007199254740993", "USD")).toBe("90071992547409.93");
});

test("ops format: money formats with the currency code and grouping", () => {
  expect(formatMoney("250000000000", "USD").replace(/\s/g, " ")).toBe("USD 2,500,000,000.00");
  expect(formatMoney("-1050", "EUR").replace(/\s/g, " ")).toBe("-EUR 10.50");
  expect(formatMoney(null, "USD")).toBe("—");
  expect(formatMoney("100", null)).toBe("—");
});

test("ops format: ages read in the largest sensible unit", () => {
  expect(formatAge(42)).toBe("42s");
  expect(formatAge(7200 + 300)).toBe("2h 5m");
  expect(formatAge(3 * 86400 + 3600)).toBe("3d 1h");
});

test("ops format: times are UTC to the minute", () => {
  expect(formatTime("2026-12-06T09:30:57Z")).toBe("2026-12-06 09:30 UTC");
  expect(formatTime(null)).toBe("—");
});

test("ops format: helpers", () => {
  expect(humanize("NEEDS_RESPONSE")).toBe("Needs response");
  expect(isUuid("0b6f8a6e-7a43-4f0e-9a0e-1b0c2d3e4f50")).toBe(true);
  expect(isUuid("pi_123")).toBe(false);
});
