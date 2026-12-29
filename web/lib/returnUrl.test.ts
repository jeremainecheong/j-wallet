import { describe, expect, it } from "vitest";
import { returnLink } from "./returnUrl";

describe("returnLink", () => {
  it("adds the order and keeps the shop's own query and fragment", () => {
    expect(returnLink("https://shop.example/thanks?cart=7#top", "o1")).toBe("https://shop.example/thanks?cart=7&order_id=o1#top");
    expect(returnLink("https://shop.example/thanks?order_id=x", "o1")).toBe("https://shop.example/thanks?order_id=o1");
  });

  it("has no link when there is no web address", () => {
    for (const url of [null, undefined, "", "javascript:alert(1)", "data:text/html,x", "nonsense"]) expect(returnLink(url, "o1")).toBeNull();
  });
});
