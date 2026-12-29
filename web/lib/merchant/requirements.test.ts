import { expect, it } from "vitest";
import { neededInWords } from "./requirements";

it("says what is needed in plain words, once each", () => {
  expect(neededInWords([])).toBe("");
  expect(neededInWords(["business_profile.mcc", "business_profile.url", "external_account", "individual.dob.day", "tos_acceptance.ip"])).toBe(
    "details about your business, a bank account for payouts, details about you, and your agreement to the terms",
  );
  expect(neededInWords(["individual.verification.document", "something_new"])).toBe("an identity document and a few more details");
});
