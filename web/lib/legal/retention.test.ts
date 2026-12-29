import { readFileSync } from "node:fs";
import { expect, it } from "vitest";
import { RETENTION } from "./retention";

it("promises what the clean-up does", () => {
  const yaml = readFileSync(new URL("../../../ruby/core/packs/personal_data/config/retention.yml", import.meta.url), "utf8");
  const rules = [...yaml.matchAll(/what: (.*)\n\s+keep: (.*)/g)].map(([, what, keep]) => ({ what, keep }));
  expect(rules.length).toBeGreaterThan(0);
  expect(RETENTION).toEqual(rules);
});
