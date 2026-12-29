import { describe, expect, it } from "vitest";
import { clientIp } from "./clientIp";

describe("clientIp", () => {
  it("takes the address our proxy saw, not one the browser claims", () => {
    expect(clientIp("1.1.1.1, 203.0.113.9", 1)).toBe("203.0.113.9");
    expect(clientIp("1.1.1.1, 203.0.113.9, 10.0.0.2", 2)).toBe("203.0.113.9");
  });

  it("copes with a missing header or fewer hops than configured", () => {
    expect(clientIp(null, 1)).toBe("");
    expect(clientIp("203.0.113.9", 3)).toBe("203.0.113.9");
    expect(clientIp("203.0.113.9", Number.NaN)).toBe("203.0.113.9");
  });
});
