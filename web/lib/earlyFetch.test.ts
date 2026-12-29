import { afterEach, describe, expect, it, vi } from "vitest";
import { ORDER_ID, earlyScript, requestBody, takeEarly } from "./earlyFetch";

const ORDER = "11111111-1111-4111-8111-111111111111";

function page(pathname: string, mark: string | null) {
  const fetch = vi.fn(async () => new Response("{}"));
  const window: Record<string, unknown> = {};
  vi.stubGlobal("window", window);
  vi.stubGlobal("localStorage", { getItem: () => mark });
  vi.stubGlobal("location", { pathname });
  vi.stubGlobal("fetch", fetch);
  return { fetch, run: (script: string) => new Function(script)() };
}

afterEach(() => vi.unstubAllGlobals());

describe("early fetch", () => {
  const wallet = { query: "query Wallet { a }", variables: { currency: "USD" } };

  it("hands over the answer once, for the same request and sign-in", () => {
    const { fetch, run } = page("/wallet", "tok");
    run(earlyScript([wallet]));
    expect(fetch).toHaveBeenCalledTimes(1);
    expect(JSON.stringify(fetch.mock.calls)).not.toContain("tok");
    expect(takeEarly(requestBody(wallet), "someone-else")).toBeNull();
    expect(takeEarly(requestBody(wallet), "tok")).toBeInstanceOf(Promise);
    expect(takeEarly(requestBody(wallet), "tok")).toBeNull();
  });

  it("asks for nothing when signed out", () => {
    const { fetch, run } = page("/wallet", null);
    run(earlyScript([wallet]));
    expect(fetch).not.toHaveBeenCalled();
  });

  it("fills in the order id from the address, and only a real one", () => {
    const checkout = { query: "query Checkout($orderId: ID!) { a }", variables: { orderId: ORDER_ID } };
    const good = page(`/checkout/${ORDER}`, "tok");
    good.run(earlyScript([checkout]));
    expect(takeEarly(requestBody({ ...checkout, variables: { orderId: ORDER } }), "tok")).not.toBeNull();
    const bad = page('/checkout/"}evil', "tok");
    bad.run(earlyScript([checkout]));
    expect(bad.fetch).not.toHaveBeenCalled();
  });

  it("cannot be broken out of by query text", () => {
    expect(earlyScript([{ query: "</script><script>alert(1)" }])).not.toContain("</script>");
  });
});
