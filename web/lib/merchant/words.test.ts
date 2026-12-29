import { expect, test } from "vitest";
import { cardStatus, disputeReason, disputeStatus, holdReason, orderStatus, payoutLine } from "./words";

test("an order says what became of its money", () => {
  const paid = { status: "completed" as const, amount_refunded: 0, refunded: false };
  expect(orderStatus({ ...paid, status: "created" }).label).toBe("Not paid yet");
  expect(orderStatus(paid).label).toBe("Paid");
  expect(orderStatus({ ...paid, amount_refunded: 400 }).label).toBe("Partly refunded");
  expect(orderStatus({ ...paid, amount_refunded: 1000, refunded: true }).label).toBe("Refunded");
});

test("staff read about the shop, not about themselves", () => {
  expect(disputeStatus("WON")).toBe("You won");
  expect(disputeStatus("WON", "staff")).toBe("Shop won");
  expect(disputeStatus("UNDER_REVIEW", "staff")).toBe("The bank is deciding");
});

test("codes without words of their own still read as a sentence", () => {
  expect(cardStatus("captured")).toBe("Charged");
  expect(disputeReason("PRODUCT_NOT_RECEIVED")).toBe("Never arrived");
  expect(payoutLine("something_new")).toBe("Something new");
  expect(holdReason({ kind: "RESERVE", reason: "" })).toBe("Safety reserve");
  expect(holdReason({ kind: "HOLD", reason: "Reviewing large orders" })).toBe("Reviewing large orders");
});
