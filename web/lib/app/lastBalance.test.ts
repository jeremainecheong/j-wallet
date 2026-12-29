import { beforeEach, describe, expect, it, vi } from "vitest";
import { asOf, lastBalance, rememberBalance } from "./lastBalance";

const money = { amountMinor: "128460", currency: "USD" };
const NOW = Date.UTC(2026, 11, 29, 12);
let installed = true;

beforeEach(() => {
  installed = true;
  const kept = new Map<string, string>();
  vi.stubGlobal("window", {
    localStorage: {
      getItem: (key: string) => kept.get(key) ?? null,
      setItem: (key: string, value: string) => void kept.set(key, value),
      removeItem: (key: string) => void kept.delete(key),
    },
    matchMedia: () => ({ matches: installed }),
  });
  vi.stubGlobal("navigator", {});
});

describe("the last known balance", () => {
  it("comes back for the same sign-in", () => {
    rememberBalance(money, "mark-1", NOW);
    expect(lastBalance("mark-1", NOW + 1000)).toEqual({ available: money, at: NOW });
  });

  it("is gone for the next person to sign in, and stays gone", () => {
    rememberBalance(money, "mark-1", NOW);
    expect(lastBalance("mark-2", NOW)).toBeNull();
    expect(lastBalance("mark-1", NOW)).toBeNull();
  });

  it("is never kept in a browser tab, or without a sign-in", () => {
    rememberBalance(money, null, NOW);
    installed = false;
    rememberBalance(money, "mark-1", NOW);
    installed = true;
    expect(lastBalance("mark-1", NOW)).toBeNull();
  });

  it("is too old to show after a month", () => {
    rememberBalance(money, "mark-1", NOW);
    expect(lastBalance("mark-1", NOW + 31 * 86_400_000)).toBeNull();
  });

  it("says the day once it is not today", () => {
    expect(asOf(NOW, NOW + 60_000)).not.toContain("December");
    expect(asOf(NOW, NOW + 3 * 86_400_000)).toContain("December");
  });
});
