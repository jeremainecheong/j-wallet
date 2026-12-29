import { afterEach, beforeEach, expect, it, vi } from "vitest";
import { follow } from "./follow";
import type { Sale, SaleStatus } from "./types";

const sale = (status: SaleStatus) => ({ status }) as Sale;

beforeEach(() => void vi.useFakeTimers());
afterEach(() => void vi.useRealTimers());

function watch(answers: (SaleStatus | "offline")[]) {
  const seen: string[] = [];
  const read = vi.fn(async () => {
    const next = answers.length > 1 ? answers.shift()! : answers[0];
    if (next === "offline") throw new Error("offline");
    return sale(next);
  });
  const watching = follow({ read, onSale: (now) => seen.push(now.status), onReach: (reached) => !reached && seen.push("offline") });
  return { read, seen, watching };
}

it("shows Paid within a second of it happening, then stops asking", async () => {
  const { read, seen } = watch(["waiting", "opened", "paying", "paid"]);
  await vi.advanceTimersByTimeAsync(900 + 350 + 350);
  expect(seen).toEqual(["waiting", "opened", "paying", "paid"]);
  await vi.advanceTimersByTimeAsync(60_000);
  expect(read).toHaveBeenCalledTimes(4);
});

it("keeps trying without a connection and catches up when it is back", async () => {
  const { seen } = watch(["waiting", "offline", "offline", "paid"]);
  await vi.advanceTimersByTimeAsync(10_000);
  expect(seen).toEqual(["waiting", "offline", "offline", "paid"]);
});

it("looks once more after a sale ran out", async () => {
  const { seen } = watch(["expired", "paid"]);
  await vi.advanceTimersByTimeAsync(10_000);
  expect(seen).toEqual(["expired", "paid"]);
});

it("never asks twice at once, and not at all once stopped", async () => {
  let done = () => {};
  const read = vi.fn(() => new Promise<Sale>((resolve) => (done = () => resolve(sale("waiting")))));
  const watching = follow({ read, onSale: () => {}, onReach: () => {} });
  watching.now();
  expect(read).toHaveBeenCalledTimes(1);
  watching.stop();
  done();
  await vi.advanceTimersByTimeAsync(10_000);
  expect(read).toHaveBeenCalledTimes(1);
});
