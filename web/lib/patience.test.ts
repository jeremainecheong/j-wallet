import { afterEach, describe, expect, it, vi } from "vitest";
import { fetchPatiently } from "./patience";

vi.mock("server-only", () => ({}));

const busy = () => new Response("{}", { status: 503, headers: { "retry-after": "2" } });
const refused = () => new TypeError("fetch failed", { cause: { code: "ECONNREFUSED" } });
const cutOff = () => new TypeError("fetch failed", { cause: { code: "UND_ERR_SOCKET" } });

function answers(...given: (Response | Error)[]) {
  const fetched = vi.fn(async () => {
    const next = given.shift();
    if (next instanceof Error) throw next;
    return next as Response;
  });
  vi.stubGlobal("fetch", fetched);
  return fetched;
}

const ask = (repeatable: boolean, waits: number[] = []) =>
  fetchPatiently("http://edge/x", { method: "POST" }, { repeatable, sleep: async (ms) => waits.push(ms) });

describe("fetchPatiently", () => {
  afterEach(() => vi.unstubAllGlobals());

  it("waits as long as it is told to when jwallet is busy, whatever the request", async () => {
    const fetched = answers(busy(), busy(), new Response("ok"));
    const waits: number[] = [];
    expect((await ask(false, waits)).status).toBe(200);
    expect(fetched).toHaveBeenCalledTimes(3);
    for (const ms of waits) expect(ms).toBeGreaterThanOrEqual(1000);
    for (const ms of waits) expect(ms).toBeLessThanOrEqual(2000);
  });

  it("gives the busy answer back in the end", async () => {
    const fetched = answers(busy(), busy(), busy(), busy(), busy());
    expect((await ask(true)).status).toBe(503);
    expect(fetched).toHaveBeenCalledTimes(4);
  });

  it("does not repeat a 503 that does not say nothing happened", async () => {
    const fetched = answers(new Response("{}", { status: 503 }));
    expect((await ask(true)).status).toBe(503);
    expect(fetched).toHaveBeenCalledTimes(1);
  });

  it("tries another server when nobody answered the first", async () => {
    answers(refused(), new Response("ok"));
    expect((await ask(false)).status).toBe(200);
  });

  it("repeats a request that was cut off only when that is harmless", async () => {
    answers(cutOff(), new Response("ok"));
    expect((await ask(true)).status).toBe(200);
    const fetched = answers(cutOff(), new Response("ok"));
    await expect(ask(false)).rejects.toThrow("fetch failed");
    expect(fetched).toHaveBeenCalledTimes(1);
  });

  it("does not start again after waiting in vain", async () => {
    const fetched = answers(new DOMException("too slow", "TimeoutError"), new Response("ok"));
    await expect(ask(true)).rejects.toThrow("too slow");
    expect(fetched).toHaveBeenCalledTimes(1);
  });
});
