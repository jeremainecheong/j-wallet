import { describe, expect, it } from "vitest";
import { covers, formatMoney, parseMoney } from "./money";

describe("formatMoney", () => {
  it("formats minor units without floats", () => {
    expect(formatMoney({ amountMinor: "123456", currency: "USD" })).toBe("$1,234.56");
    expect(formatMoney({ amountMinor: "5", currency: "USD" })).toBe("$0.05");
  });

  it("keeps precision past 2^53", () => {
    expect(formatMoney({ amountMinor: "9007199254740993", currency: "USD" })).toBe("$90,071,992,547,409.93");
  });

  it("handles zero-decimal currencies", () => {
    expect(formatMoney({ amountMinor: "1500", currency: "JPY" })).toBe("¥1,500");
  });
});

describe("covers", () => {
  it("compares amounts in the same currency", () => {
    expect(covers({ amountMinor: "1000", currency: "USD" }, { amountMinor: "1000", currency: "USD" })).toBe(true);
    expect(covers({ amountMinor: "999", currency: "USD" }, { amountMinor: "1000", currency: "USD" })).toBe(false);
    expect(covers({ amountMinor: "5000", currency: "EUR" }, { amountMinor: "1000", currency: "USD" })).toBe(false);
  });
});

describe("parseMoney", () => {
  it("parses whole and decimal amounts into minor units", () => {
    expect(parseMoney("12", "USD")).toEqual({ amountMinor: "1200", currency: "USD" });
    expect(parseMoney(" 1,234.5 ", "USD")).toEqual({ amountMinor: "123450", currency: "USD" });
    expect(parseMoney("0.01", "USD")).toEqual({ amountMinor: "1", currency: "USD" });
    expect(parseMoney("500", "JPY")).toEqual({ amountMinor: "500", currency: "JPY" });
  });

  it("rejects zero, negatives, junk and extra decimals", () => {
    for (const bad of ["", "0", "0.00", "-1", "1e3", "abc", "1.234", "1.2.3", "Infinity", "NaN"]) {
      expect(parseMoney(bad, "USD")).toBeNull();
    }
    expect(parseMoney("1.5", "JPY")).toBeNull();
  });
});
