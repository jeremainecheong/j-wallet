import { expect, test } from "vitest";
import type { Hold } from "./api";
import { setAside } from "./holds";

const hold = (changes: Partial<Hold>): Hold => ({
  id: "h", kind: "hold", amount: 407, currency: "usd", reason: "Payment being checked", status: "active", source_type: "risk.review", source: "r-1", release_after: null, ...changes,
});
const dispute = (source: string, amount: number) => hold({ reason: "dispute", source_type: "cases.dispute", source, amount });
const reserve = (amount: number, release_after: number) => hold({ kind: "reserve", reason: "rolling reserve", source_type: "funds.release", source: null, amount, release_after });

test("each dispute has a line that leads to it", () => {
  expect(setAside([dispute("d-1", 2400), dispute("d-2", 6500)])).toMatchObject([
    { reason: "A disputed payment", href: "/dashboard/disputes/d-1", amount: "2400", parts: 1 },
    { reason: "A disputed payment", href: "/dashboard/disputes/d-2", amount: "6500", parts: 1 },
  ]);
});

test("payments that wait for the same reason are one line", () => {
  const [line, ...others] = setAside([hold({ source: "r-1" }), hold({ source: "r-2", amount: "9007199254740993" })]);
  expect(others).toEqual([]);
  expect(line).toMatchObject({ reason: "2 payments being checked", href: "/dashboard/protection", amount: "9007199254741400", parts: 2, from: null });
  expect(setAside([hold({})])[0].reason).toBe("Payment being checked");
});

test("a reserve says when the first part of it comes back", () => {
  expect(setAside([reserve(300, 2000), reserve(200, 1000)])).toMatchObject([{ reason: "Safety reserve for refunds", href: undefined, amount: "500", parts: 2, from: 1000 }]);
  expect(setAside([hold({ reason: "Looking at large orders", source_type: null, source: null })])).toMatchObject([{ reason: "Looking at large orders", from: null, href: undefined }]);
});
