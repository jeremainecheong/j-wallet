// Run with `npm test` (node --test; Node strips the TypeScript types).
import assert from "node:assert/strict";
import { test } from "node:test";
import { formatAge, formatMoney, formatTime, humanize, isUuid, minorToDecimal } from "./format.ts";

test("minor units become exact decimals per currency", () => {
  assert.equal(minorToDecimal("123456", "USD"), "1234.56");
  assert.equal(minorToDecimal("-5", "USD"), "-0.05");
  assert.equal(minorToDecimal("5000", "JPY"), "5000");
  assert.equal(minorToDecimal("1234", "KWD"), "1.234");
  // Beyond Number.MAX_SAFE_INTEGER: no float rounding.
  assert.equal(minorToDecimal("9007199254740993", "USD"), "90071992547409.93");
});

test("money formats with the currency code and grouping", () => {
  assert.equal(formatMoney("250000000000", "USD").replace(/\s/g, " "), "USD 2,500,000,000.00");
  assert.equal(formatMoney("-1050", "EUR").replace(/\s/g, " "), "-EUR 10.50");
  assert.equal(formatMoney(null, "USD"), "—");
  assert.equal(formatMoney("100", null), "—");
});

test("ages read in the largest sensible unit", () => {
  assert.equal(formatAge(42), "42s");
  assert.equal(formatAge(7200 + 300), "2h 5m");
  assert.equal(formatAge(3 * 86400 + 3600), "3d 1h");
});

test("times are UTC to the minute", () => {
  assert.equal(formatTime("2026-12-06T09:30:57Z"), "2026-12-06 09:30 UTC");
  assert.equal(formatTime(null), "—");
});

test("helpers", () => {
  assert.equal(humanize("NEEDS_RESPONSE"), "Needs response");
  assert.equal(isUuid("0b6f8a6e-7a43-4f0e-9a0e-1b0c2d3e4f50"), true);
  assert.equal(isUuid("pi_123"), false);
});
