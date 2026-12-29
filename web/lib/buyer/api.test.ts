import { describe, expect, it, vi } from "vitest";
import { harmlessTwice } from "./api";

vi.mock("server-only", () => ({}));
vi.mock("next/headers", () => ({ headers: vi.fn() }));

describe("harmlessTwice", () => {
  const body = (query: string, input?: Record<string, unknown>) => JSON.stringify({ query, variables: input ? { input } : {} });

  it("is true for reading, and for what carries an idempotency key", () => {
    expect(harmlessTwice(body("\n  query Wallet { viewer { id } }"))).toBe(true);
    expect(harmlessTwice(body("mutation SendMoney($input: X!) { a }", { idempotencyKey: "k" }))).toBe(true);
  });

  it("is false for anything else", () => {
    expect(harmlessTwice(body("mutation StartSignIn($input: X!) { a }", { email: "a@b.c" }))).toBe(false);
    expect(harmlessTwice("not json")).toBe(false);
  });
});
