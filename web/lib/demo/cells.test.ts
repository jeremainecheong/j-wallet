import { expect, test } from "vitest";
import breakRun from "./cellsBreak.json";
import busyRun from "./cellsBusy.json";
import { breaks, cellOf, film, isBroken, loadAt, measured, needs, phaseAt, relief, soFar, starts, visits, type Run } from "./cells";
import { filmLength, ranAt } from "./move";

const run: Run = {
  recorded: "2026-12-31",
  wrong: 0,
  mode: "busy",
  cells: ["a", "b", "c"],
  shops: [{ cell: "a" }, { cell: "b" }],
  phases: [{ name: "before", from: 1000, to: 2000 }, { name: "rush", from: 2000, to: 30_000 }],
  visits: [[1500, 0, 1, 100, 0], [9000, 0, 0, 2000, 1], [9000, 1, 0, 50, 0], [9000, 1, 2, 50, 0]],
  load: [{ at: 5, a: 0.9, b: 0.2, c: 0.2 }, { at: 15, a: 0.8, b: 0.2, c: 0.2 }, { at: 21, a: 0.5, b: 0.4, c: 0.2 }, { at: 26, a: 0.7, b: 0.4, c: 0.2 }],
  moves: [{ at: 10_000, shop: 0, to: "c", closed: 500 }],
};

test("a shop is where it last moved to, and pays there whoever waited for it", () => {
  expect([9999, 10_000].map((ms) => cellOf(run, 0, ms))).toEqual([0, 2]);
  expect(visits(run).map(({ cell }) => cell)).toEqual([0, 2, 1, 1]);
});

test("it tells apart who needs the cell in trouble", () => {
  expect(visits(run).map((visit) => needs(run, visit))).toEqual(["shop", "shop", "wallet", "nothing"]);
});

test("it counts who has paid and who waits", () => {
  expect(soFar(visits(run), 9060)).toEqual({ paid: 3, waiting: 1 });
});

test("the relief leaves out figures that are still about the time before", () => {
  const { worst, after } = relief(run);
  expect(worst).toBe(0.9);
  expect(after).toBeCloseTo(0.6);
  expect(loadAt(run, 0, 16_000)).toBe(0.8);
});

test("nobody else noticed the broken cell in the run on the page", () => {
  const recorded = breakRun as unknown as Run;
  expect(recorded.wrong).toBe(0);
  expect(breaks(recorded)).toHaveLength(3);
  expect(isBroken(recorded, breaks(recorded)[0].from + 1)).toBe(true);
  const others = measured(recorded).filter((visit) => needs(recorded, visit) === "nothing");
  expect(others.length).toBeGreaterThan(800);
  expect(others.filter(({ again }) => again)).toEqual([]);
});

test("shops left the busy cell in the run on the page, and it got better", () => {
  const recorded = busyRun as unknown as Run;
  expect(recorded.wrong).toBe(0);
  expect(recorded.moves!.length).toBeGreaterThan(0);
  expect(recorded.moves!.every(({ shop, to }) => recorded.shops[shop].cell === "a" && to !== "a")).toBe(true);
  const { worst, after } = relief(recorded);
  expect(after).toBeLessThan(worst - 0.2);
  const parts = film(recorded);
  expect(phaseAt(recorded, starts(recorded))).toBe("before");
  expect(ranAt(parts, filmLength(parts))).toBe(recorded.phases.at(-1)!.to);
});
