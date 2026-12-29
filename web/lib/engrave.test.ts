import { describe, expect, it } from "vitest";
import { finishFor, hash, rosetteFor, rosettePath } from "./engrave";

const NAMES = ["Fern & Field Coffee", "Northside Books", "Halfmoon Records", "Osteria Lume", "", "日本の店"];

describe("engraving", () => {
  it("gives a name the same coin every time", () => {
    for (const name of NAMES) {
      expect(rosetteFor(name)).toEqual(rosetteFor(name));
      expect(finishFor(name)).toBe(finishFor(name));
    }
  });

  it("tells names apart", () => {
    expect(new Set(NAMES.map(hash)).size).toBe(NAMES.length);
    expect(new Set(NAMES.map((n) => rosettePath(rosetteFor(n), 40))).size).toBe(NAMES.length);
  });

  it("keeps the line inside its radius, whatever the name", () => {
    for (let i = 0; i < 200; i++) {
      const path = rosettePath(rosetteFor(`shop ${i}`), 40, 4);
      const points = path.slice(1, -1).split("L").map((p) => p.split(" ").map(Number));
      for (const [x, y] of points) expect(Math.hypot(x, y)).toBeLessThanOrEqual(40.1);
    }
  });
});
