import { readFileSync } from "node:fs";
import { join } from "node:path";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { checkPayment } from "./check";
import { ProofError } from "./proof";
import { lastSeen, saw } from "./record";
import { treeRows } from "./tree";
import { historyWords, line } from "./words";

const vectors = JSON.parse(readFileSync(join(process.cwd(), "../test/ledger_log/vectors.json"), "utf8"));
const kept = new Map<string, string>();
const answer = vi.fn();

beforeEach(() => {
  kept.clear();
  answer.mockReset();
  vi.stubGlobal("window", { localStorage: { getItem: (key: string) => kept.get(key) ?? null, setItem: (key: string, value: string) => kept.set(key, value) } });
  vi.stubGlobal("fetch", async (path: string) => Response.json(answer(path)));
});

describe("checkPayment", () => {
  it("remembers the record on the first look and recognises it on the second", async () => {
    const first = await checkPayment(vectors.receipt);
    expect(first.history).toBe("first");
    expect(line(first.entries[0])).toEqual({ what: "Paid", amount: "$50.00" });
    expect(lastSeen()?.size).toBe(700);
    expect(historyWords(await checkPayment(vectors.receipt))).toMatch(/^All 700 entries/);
  });

  it("accepts a new record only with a public reason, and keeps the evidence otherwise", async () => {
    const other = { origin: "jwallet/books/other", size: 9, root: "x", note: "", key: "k" };
    saw(other);
    answer.mockReturnValue({ ended: [] });
    await expect(checkPayment(vectors.receipt)).rejects.toMatchObject({ failure: "history" });
    expect(lastSeen()).toEqual(other);
    answer.mockReturnValue({ ended: [{ origin: other.origin, reason: "A disk failed." }] });
    expect(historyWords(await checkPayment(vectors.receipt))).toContain("A disk failed.");
  });

  it("does not forget a record that no longer fits", async () => {
    await checkPayment(vectors.receipt);
    const wrong = { ...lastSeen()!, root: btoa("something else that is 32 bytes.") };
    kept.set("jwallet.books.seen", JSON.stringify(wrong));
    await expect(checkPayment(vectors.receipt)).rejects.toBeInstanceOf(ProofError);
    expect(lastSeen()).toEqual(wrong);
  });

  it("starts afresh from storage it cannot read", () => {
    kept.set("jwallet.books.seen", "{");
    expect(lastSeen()).toBeNull();
  });
});

describe("treeRows", () => {
  it("gives a different top for any change, and the same one for the same texts", async () => {
    const top = async (...texts: string[]) => (await treeRows(texts)).at(-1)![0];
    const tops = await Promise.all([top("a", "b", "c"), top("a", "c", "b"), top("a", "b"), top("a", "b", "c", "c"), top("a", "b", "d")]);
    expect(new Set(tops).size).toBe(5);
    expect(await top("a", "b", "c")).toBe(tops[0]);
  });
});
