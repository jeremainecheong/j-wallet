import { describe, expect, it } from "vitest";
import { isSameOrigin } from "./sameOrigin";

const check = (headers: Record<string, string>) => isSameOrigin(new Headers(headers));

describe("isSameOrigin", () => {
  it("trusts what the browser says about who sent the request", () => {
    expect(check({ "sec-fetch-site": "same-origin" })).toBe(true);
    for (const site of ["cross-site", "same-site", "none"]) {
      expect(check({ "sec-fetch-site": site, origin: "https://pay.test", host: "pay.test" })).toBe(false);
    }
  });

  it("falls back to comparing the origin with the host", () => {
    expect(check({ origin: "https://pay.test", host: "pay.test" })).toBe(true);
    expect(check({ origin: "https://pay.test", host: "web:3000", "x-forwarded-host": "pay.test" })).toBe(true);
    expect(check({ origin: "https://evil.test", host: "pay.test" })).toBe(false);
    expect(check({ origin: "null", host: "pay.test" })).toBe(false);
  });

  it("refuses a request that says nothing", () => {
    expect(check({ host: "pay.test" })).toBe(false);
  });
});
