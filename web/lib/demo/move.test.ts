import { expect, test } from "vitest";
import recording from "./moveRecording.json";
import { caught, filmLength, openOn, payments, phaseAt, ranAt, shownAt, soFar, speedAt, stretches, type Recording, type Switch } from "./move";

const steps = { close: 50, drain: 250, check: 50, open: 50 };
const switches: Switch[] = [
  { to: "second", closed: 10_000, for: 400, steps },
  { to: "home", closed: 20_000, for: 400, steps },
];

test("the film slows down around a switch and keeps both clocks in step", () => {
  const parts = stretches({ switches, lasts: 30_000 });
  expect(parts.map(({ from, to }) => [from, to])).toEqual([[0, 9850], [9850, 10_900], [10_900, 19_850], [19_850, 20_900], [20_900, 30_000]]);
  for (const ms of [0, 5000, 9850, 10_200, 15_000, 30_000]) expect(ranAt(parts, shownAt(parts, ms))).toBeCloseTo(ms);
  expect(speedAt(parts, shownAt(parts, 10_200))).toBeLessThan(1);
  expect(ranAt(parts, filmLength(parts) + 1000)).toBe(30_000);
});

test("the shop is on one side, or on neither while it changes", () => {
  expect([0, 10_200, 10_400, 20_399, 20_400].map((ms) => openOn(switches, ms))).toEqual(["home", null, "second", null, "home"]);
});

test("a payment that meets a closed door is paid on the other side", () => {
  const all = payments({ switches, payments: [[9000, 80, 1], [10_100, 500, 1], [10_100, 60, 0]] } as unknown as Recording);
  expect(all.map(({ side }) => side)).toEqual(["home", "second", "home"]);
  expect(caught(all, switches)).toEqual([all[1]]);
  expect(soFar(all, 10_200)).toEqual({ paid: 2, waiting: 1 });
});

test("the run on the page is a whole one", () => {
  const run = recording as unknown as Recording;
  expect(run.failed).toBe(0);
  expect(run.switches.map(({ to }) => to)).toEqual(["second", "home"]);
  expect(phaseAt(run, 0)).toBe("selling");
  expect(phaseAt(run, run.copy.from + 1)).toBe("copying");
  expect(phaseAt(run, run.lasts)).toBe("back");
  expect(run.payments.every(([asked, took]) => asked >= 0 && asked + took <= run.lasts)).toBe(true);
});
