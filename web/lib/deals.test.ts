import { describe, expect, it } from "vitest";
import { backTo } from "./deals";

describe("backTo", () => {
  it("returns to a page that takes payment, and nowhere else", () => {
    expect(backTo("?then=%2Fpay%2Fflat-white")).toBe("/pay/flat-white");
    expect(backTo("?then=/checkout/0b7c-1")).toBe("/checkout/0b7c-1");
    for (const other of ["", "?then=//evil.example/pay/x", "?then=https://evil.example", "?then=/wallet", "?then=/pay/x/../../y"]) expect(backTo(other)).toBeNull();
  });
});
