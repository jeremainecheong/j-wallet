import { expect, test } from "vitest";
import { cardStatus, deliveryProblem, disputeReason, disputeStatus, holdReason, orderStatus, payoutLine } from "./words";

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

test("a webhook that did not arrive says where to look", () => {
  expect(deliveryProblem(200, null)).toBeNull();
  expect(deliveryProblem(302, "HTTP 302")).toMatch(/do not follow redirects/);
  expect(deliveryProblem(404, "HTTP 404")).toMatch(/typing mistake/);
  expect(deliveryProblem(500, "HTTP 500")).toMatch(/on your server/);
  expect(deliveryProblem(null, "Net::ReadTimeout: Net::ReadTimeout")).toMatch(/too long/);
  expect(deliveryProblem(null, "Errno::ECONNREFUSED: Connection refused")).toMatch(/running/);
  expect(deliveryProblem(null, "Jwallet::WebhookDispatcher::UrlGuard::Rejected: x resolves to a non-public address 10.0.0.1")).toMatch(/private/);
  expect(deliveryProblem(null, "Jwallet::WebhookDispatcher::UrlGuard::Rejected: shop.example does not resolve")).toMatch(/could not find/);
});
