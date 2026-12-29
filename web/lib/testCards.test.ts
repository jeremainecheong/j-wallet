import { describe, expect, it } from "vitest";
import { TEST_CARDS, cardBrand, formatCardNumber, formatExpiry, testPaymentMethod } from "./testCards";

const today = new Date(2026, 11, 29);
const card = (over = {}) => ({ number: "4242 4242 4242 4242", expiry: "12 / 30", cvc: "123", ...over });

describe("card form", () => {
  it("groups the number by brand", () => {
    expect(formatCardNumber("42424242424242429")).toBe("4242 4242 4242 4242");
    expect(formatCardNumber("371449635398431")).toBe("3714 496353 98431");
    expect(formatCardNumber("42a4")).toBe("424");
    expect(cardBrand("5555")).toBe("mastercard");
  });

  it("formats the expiry as it is typed", () => {
    expect(["1", "12", "123", "1230", "5", "12 / "].map(formatExpiry)).toEqual(["1", "12", "12 / 3", "12 / 30", "05", "12"]);
  });

  it("knows every listed test card by its brand", () => {
    for (const { number, brand, id } of TEST_CARDS) {
      expect(cardBrand(number)).toBe(brand);
      expect(testPaymentMethod(card({ number, cvc: brand === "amex" ? "1234" : "123" }), today)).toEqual({ id });
    }
  });

  it("points at the field to correct", () => {
    const field = (over: object) => testPaymentMethod(card(over), today);
    expect(field({ number: "4242" })).toMatchObject({ field: "number" });
    expect(field({ number: "4111 1111 1111 1111" })).toMatchObject({ field: "number", message: expect.stringContaining("test card") });
    expect(field({ expiry: "13 / 30" })).toMatchObject({ field: "expiry" });
    expect(field({ expiry: "11 / 26" })).toMatchObject({ field: "expiry", message: "This card has expired." });
    expect(field({ expiry: "12 / 26" })).toEqual({ id: "pm_card_visa" });
    expect(field({ cvc: "12" })).toMatchObject({ field: "cvc" });
  });
});
