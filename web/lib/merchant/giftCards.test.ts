import { describe, expect, it } from "vitest";
import { standing } from "./giftCards";

describe("standing", () => {
  it("says how a sold gift card is doing", () => {
    const of = (status: "ACTIVE" | "FROZEN" | "CANCELLED", left: number) => standing({ status, left, value: 5_000 }, "USD");
    expect(of("ACTIVE", 5_000)).toMatchObject({ label: "Not used yet", text: "$50.00 left" });
    expect(of("ACTIVE", 1_250)).toMatchObject({ label: "In use", text: "$12.50 left" });
    expect(of("ACTIVE", 0)).toMatchObject({ label: "Spent", text: "All spent" });
    expect(of("FROZEN", 5_000).label).toBe("On hold");
    expect(of("CANCELLED", 0)).toMatchObject({ label: "Cancelled", text: "Nothing left" });
  });
});
