import { describe, expect, it } from "vitest";
import { within } from "./within";

const never = (until: AbortSignal) => new Promise<never>((_, reject) => until.addEventListener("abort", () => reject(new Error("stopped"))));

describe("within", () => {
  it("gives back what comes in time", async () => {
    await expect(within(1000, async () => "in time")).resolves.toBe("in time");
  });

  it("stops waiting for what never comes", async () => {
    await expect(within(10, never)).rejects.toThrow("stopped");
  });

  it("stops with the signal it is given, also one that is stopped already", async () => {
    const own = new AbortController();
    const waiting = within(60_000, never, own.signal);
    own.abort();
    await expect(waiting).rejects.toThrow("stopped");
    let stopped = false;
    await within(60_000, async (until) => void (stopped = until.aborted), own.signal);
    expect(stopped).toBe(true);
  });
});
