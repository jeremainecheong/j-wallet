import { describe, expect, it } from "vitest";
import { inboxPath, parseInboxUrl } from "./useInboxUrl";

describe("inbox links", () => {
  it("round-trips an address with a plus sign", () => {
    const url = { to: "ana+shop@example.com", id: "e-1" };
    expect(parseInboxUrl(inboxPath(url).replace("/inbox", ""))).toEqual(url);
  });

  it("is plain /inbox with nothing chosen, and tidies typed addresses", () => {
    expect(inboxPath({ to: "", id: "" })).toBe("/inbox");
    expect(parseInboxUrl("?to=%20Ana@Example.com ")).toEqual({ to: "ana@example.com", id: "" });
  });
});
