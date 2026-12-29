import { describe, expect, it } from "vitest";
import { newTraceparent } from "./trace";

describe("newTraceparent", () => {
  it("is a sampled W3C trace context header", () => {
    expect(newTraceparent()).toMatch(/^00-[0-9a-f]{32}-[0-9a-f]{16}-01$/);
  });

  it("starts a new trace each time", () => {
    expect(newTraceparent()).not.toBe(newTraceparent());
  });
});
