import { describe, expect, it } from "vitest";
import { checkErrorMessage, countryName, describeLimits, TIER_LIMITS } from "./identity";

describe("describeLimits", () => {
  it("says sending is not allowed for unverified buyers", () => {
    expect(describeLimits(TIER_LIMITS.UNVERIFIED)).toEqual([
      { label: "Wallet balance", value: "$250.00" },
      { label: "Top-ups per 30 days", value: "$250.00" },
      { label: "Send to people, each time", value: "Not allowed" },
      { label: "Send to people per 30 days", value: "Not allowed" },
    ]);
  });

  it("shows a missing limit as no limit", () => {
    const rows = describeLimits(TIER_LIMITS.VERIFIED);
    expect(rows[0]).toEqual({ label: "Wallet balance", value: "No limit" });
    expect(rows[2]).toEqual({
      label: "Send to people, each time",
      value: "$10,000.00",
    });
    expect(rows[3]).toEqual({
      label: "Send to people per 30 days",
      value: "No limit",
    });
  });

  it("formats in the wallet's currency", () => {
    expect(describeLimits(TIER_LIMITS.BASIC, "JPY")[0].value).toBe("¥200,000");
  });
});

describe("checkErrorMessage", () => {
  it("explains known Stripe Identity errors and falls back for others", () => {
    expect(checkErrorMessage(null)).toBeNull();
    expect(checkErrorMessage("document_expired")).toBe("The document has expired.");
    expect(checkErrorMessage("something_new")).toBe("The check did not pass.");
  });
});

describe("countryName", () => {
  it("names a region code", () => {
    expect(countryName("SG")).toBe("Singapore");
  });
});
