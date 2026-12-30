import { expect, test } from "vitest";
import { parseTour, STEPS } from "./tour";

test("a tour goes on where it was, and nothing else counts as one", () => {
  const tour = { orderId: "o1", paymentId: null, step: 1 };
  expect(parseTour(JSON.stringify(tour))).toEqual(tour);
  for (const kept of [null, "", "{", "null", "[]", '{"orderId":"o1","step":9}', '{"orderId":"o1","step":-1}', '{"step":1}']) expect(parseTour(kept)).toBeNull();
});

test("every step shows the same sale", () => {
  const tour = { orderId: "o1", paymentId: "p1", step: 0 };
  expect(STEPS.map((step) => step.at(tour))).toEqual(["/checkout/o1", "/dashboard/orders/o1", "/ledger?q=p1", "/books"]);
});
