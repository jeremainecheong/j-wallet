import { expect, test } from "vitest";
import { cardStatus, disputeReason, holdReason, orderStatus, payoutLine } from "./words";

test("an order says what became of its money", () => {
  const paid = { status: "completed" as const, amount: 1000 };
  expect(orderStatus({ status: "created", amount: 1000 }).label).toBe("Not paid yet");
  expect(orderStatus(paid).label).toBe("Paid");
  expect(orderStatus(paid, BigInt(400)).label).toBe("Partly refunded");
  expect(orderStatus(paid, BigInt(1000)).label).toBe("Refunded");
});

test("codes without words of their own still read as a sentence", () => {
  expect(cardStatus("captured")).toBe("Charged");
  expect(disputeReason("PRODUCT_NOT_RECEIVED")).toBe("Never arrived");
  expect(payoutLine("something_new")).toBe("Something new");
  expect(holdReason({ kind: "RESERVE", reason: "" })).toBe("Safety reserve");
  expect(holdReason({ kind: "HOLD", reason: "Reviewing large orders" })).toBe("Reviewing large orders");
});
