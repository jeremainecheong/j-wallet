import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { consequences, describeFinding, describeRule, SIGNALS, SIGNALS_OF } from "./risk";

// Amounts are joined with a space that does not break.
const plain = (words: string) => words.replaceAll("\u00a0", " ");

describe("the facts staff read", () => {
  it("has words and the right unit for every fact core knows", () => {
    const ruby = readFileSync(new URL("../../../ruby/core/packs/risk/app/services/risk/signals.rb", import.meta.url), "utf8");
    const names = [...ruby.matchAll(/^\s+"(\w+)" => (?:%w\[\w+ |\[.*")(\w+)"?\],?$/gm)].map(([, name, unit]) => [name, unit]);
    expect(names.length).toBeGreaterThan(15);
    expect(Object.entries(SIGNALS).map(([name, [, unit]]) => [name, unit])).toEqual(names);
  });

  it("only offers facts that have words", () => {
    for (const names of Object.values(SIGNALS_OF)) for (const name of names) expect(SIGNALS).toHaveProperty(name);
  });
});

it("says a rule as a sentence", () => {
  const conditions = [
    { signal: "amount", op: "at_least", value: 50_000 },
    { signal: "new_device", op: "is", value: true },
  ];
  expect(plain(describeRule({ operation: "transfer", conditions, action: "HOLD" }))).toBe(
    "Transfer with amount at least USD 500.00 and browser first used today: keep it waiting for a person.",
  );
});

it("says what a decision does to the money", () => {
  const money = { amountMinor: "12000", currency: "USD" };
  expect(plain(consequences({ operation: "card_payment", ...money }).decline)).toContain("USD 120.00 back");
  expect(consequences({ operation: "transfer", ...money }).approve).toMatch(/^Nothing has moved yet\. The customer/);
  expect(consequences({ operation: "payout", ...money }).approve).toContain("The shop");
});

it("has words for every pattern that is looked for", () => {
  const python = readFileSync(new URL("../../../python/fraud_watch/src/fraud_watch/patterns.py", import.meta.url), "utf8");
  const patterns = new Set([...python.matchAll(/(?:Gathering|Finding)\("(\w+)", "(buyer|address|guests)"/g)].map(([, pattern]) => pattern));
  expect(patterns.size).toBe(4);
  for (const pattern of patterns) expect(describeFinding({ pattern, kind: "buyer", evidence: {} }).name).not.toBe(pattern);
});
