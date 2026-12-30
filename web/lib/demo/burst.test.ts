import { describe, expect, it } from "vitest";
import { add, along, bend, paces, right, seat, type Answer, type Burst, type BurstWire } from "./burst";

const answer = (at: number, result: Answer["result"] = "paid"): Answer => ({ number: at, from: 0, to: 1, amount: 100, at, took: 10, copies: 1, result });
const wire = (facts: Partial<BurstWire> = {}): BurstWire =>
  ({ id: "a", state: "running", figures: { mixed_up: 0, failed: 0 }, proof: null, answers: [[7, 3, 4, 125, 90, 12.5, 2, "paid"]], samples: [[100, [1, 2], 3, 1.5]], ...facts }) as BurstWire;

describe("add", () => {
  it("reads rows and keeps what was seen before", () => {
    const first = add(null, wire());
    expect(first.answers).toEqual([{ number: 7, from: 3, to: 4, amount: 125, at: 90, took: 12.5, copies: 2, result: "paid" }]);
    expect(first.samples).toEqual([{ at: 100, balances: [1, 2], limit: 3, others: 1.5 }]);
    expect(add(first, wire({ answers: [] })).answers).toHaveLength(1);
  });

  it("starts afresh with another burst", () => {
    expect(add(add(null, wire()), wire({ id: "b" })).answers).toHaveLength(1);
  });
});

it("is right only when it is over and every check agrees", () => {
  const done = (ok: boolean, mixed_up = 0) => ({ ...add(null, wire()), state: "done", proof: [{ ok }], figures: { mixed_up, failed: 0 } }) as unknown as Burst;
  expect([done(true), done(false), done(true, 1), add(null, wire())].map(right)).toEqual([true, false, false, false]);
});

it("counts what was paid in each stretch, as payments a second", () => {
  const answers = [answer(10), answer(240), answer(260), answer(300, "declined"), answer(510)];
  expect(paces(answers, 700)).toEqual([8, 4, 4]);
  expect(paces(answers, 520)).toEqual([8, 4]);
  expect(paces([], 0)).toEqual([]);
});

it("bends every payment round the middle, where the total stands", () => {
  for (let from = 0; from < 12; from++)
    for (let to = 0; to < 12; to++) {
      if (from === to) continue;
      const [a, b, c] = [seat(from, 12, 100), seat(to, 12, 100), bend(from, to, 12, 100)];
      const nearest = Math.min(...Array.from({ length: 41 }, (_, i) => along(a, c, b, i / 40)).map(({ x, y }) => Math.hypot(x, y)));
      expect(nearest).toBeGreaterThan(44);
    }
});
