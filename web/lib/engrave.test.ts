import { describe, expect, it } from "vitest";
import { finishFor, hash } from "./engrave";

const NAMES = ["Fern & Field Coffee", "Northside Books", "Halfmoon Records", "Osteria Lume", "", "日本の店"];

describe("a number from a name", () => {
  it("gives a name the same paint every time", () => {
    for (const name of NAMES) expect(finishFor(name)).toBe(finishFor(name));
  });

  it("tells names apart", () => {
    expect(new Set(NAMES.map(hash)).size).toBe(NAMES.length);
  });
});
