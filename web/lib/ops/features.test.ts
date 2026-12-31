import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { CHANGES, describeChange, isFeatureKey, whoHasIt } from "./features";

const CORE = "../../../ruby/core/packs/features/app";
const core = (path: string) => readFileSync(new URL(`${CORE}/${path}`, import.meta.url), "utf8");

describe("who has a feature", () => {
  it.each([
    [true, 100, 0, 0, "Off for everyone"],
    [false, 100, 0, 0, "On for everyone"],
    [false, 100, 0, 1, "On, except at 1 shop"],
    [false, 0, 0, 3, "Not on yet"],
    [false, 0, 2, 0, "On at 2 shops"],
    [false, 10, 0, 1, "On at 10% of shops"],
    [false, 10, 1, 0, "On at 10% of shops, and 1 shop chosen"],
  ])("stopped %s, %i percent, %i on, %i off", (stopped, percentage, shops_on, shops_off, words) => {
    expect(whoHasIt({ stopped, percentage, shops_on, shops_off })).toBe(words);
  });
});

describe("changes", () => {
  it("has words for everything core can do", () => {
    const actions = core("services/features/desk.rb").match(/ACTIONS = %w\[([A-Z_ ]+)\]/)?.[1].split(" ");
    expect([...CHANGES]).toEqual(actions);
    for (const action of CHANGES) expect(describeChange({ action, percentage: 10, shop: "Fern & Field" })).toMatch(/^[A-Z].+/);
  });

  it("opens the page of every feature in the catalogue", () => {
    const keys = [...core("public/features/catalog.rb").matchAll(/key: "(\w+)"/g)].map(([, key]) => key);
    expect(keys.length).toBeGreaterThan(5);
    expect(keys.every(isFeatureKey)).toBe(true);
  });
});
