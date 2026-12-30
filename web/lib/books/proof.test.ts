import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  checkHistory,
  checkReceipt,
  entryLeaf,
  fromBase64,
  hashLeaf,
  onlyGrew,
  type ReceiptPart,
  rootFromInclusion,
  type SealedReceipt,
  toBase64,
} from "./proof";

// Written by core (test/ledger_log/vectors.rb) and read by every program that checks the log.
const vectors = JSON.parse(readFileSync(join(process.cwd(), "../test/ledger_log/vectors.json"), "utf8"));
const { roots, inclusion, consistency } = vectors.tree as {
  roots: Record<string, string>;
  inclusion: { index: number; size: number; path: string[] }[];
  consistency: { earlier: number; size: number; path: string[] }[];
};
const receipt = vectors.receipt as SealedReceipt;
const leafOf = async (index: number) => (index === 300 ? fromBase64(vectors.entry.leaf) : hashLeaf(new TextEncoder().encode(`entry ${index}`)));
const at = (size: number) => ({ size, root: fromBase64(roots[size]) });
const changed = (text: string) => {
  const bytes = fromBase64(text);
  bytes[0] ^= 1;
  return toBase64(bytes);
};

describe("the hashes", () => {
  it("finds every entry where core put it", async () => {
    for (const { index, size, path } of inclusion) {
      const root = await rootFromInclusion(await leafOf(index), index, size, path.map(fromBase64));
      expect(root && toBase64(root)).toBe(roots[size]);
    }
  });

  it("does not find an entry anywhere else, or with a hash left out", async () => {
    const { index, size, path } = inclusion.find((one) => one.index === 300)!;
    const leaf = await leafOf(index);
    for (const [where, hashes] of [[299, path], [301, path], [index, path.slice(1)], [index, path.slice(0, -1)], [index, [...path, path[0]]], [size, path]] as const) {
      const root = await rootFromInclusion(leaf, where, size, hashes.map(fromBase64));
      expect(root && toBase64(root)).not.toBe(roots[size]);
    }
  });

  it("sees that the log only grew, between any two sizes", async () => {
    for (const { earlier, size, path } of consistency) expect(await onlyGrew(at(earlier), at(size), path.map(fromBase64))).toBe(true);
  });

  it("sees that it did not when anything is different", async () => {
    for (const { earlier, size, path } of consistency) {
      const other = { size: earlier, root: fromBase64(changed(roots[earlier])) };
      expect(await onlyGrew(other, at(size), path.map(fromBase64))).toBe(false);
      expect(await onlyGrew(at(earlier), { size, root: fromBase64(changed(roots[size])) }, path.map(fromBase64))).toBe(false);
      expect(await onlyGrew(at(earlier), at(size), path.slice(1).map(fromBase64))).toBe(false);
    }
  });

  it("reads an entry with some parts hidden as the same entry", async () => {
    const parts = vectors.entry.parts as { text: string; salt: string; hash: string }[];
    const hidden: ReceiptPart[] = parts.map(({ text, salt, hash }, i) => (i === 1 ? { text, salt } : { hash }));
    expect(toBase64(await entryLeaf(hidden))).toBe(vectors.entry.leaf);
  });
});

describe("a receipt", () => {
  it("is good, and says what was paid without saying what the shop got", async () => {
    const { checkpoint, entries } = await checkReceipt(receipt);
    expect(checkpoint).toMatchObject({ origin: "jwallet/books/0a1b2c3d", size: 700 });
    expect(entries[0].journal).toMatchObject({ kind: "wallet_payment", at: new Date(1_798_000_000_123) });
    expect(entries[0].postings.map(({ purpose, amount }) => [purpose, amount])).toEqual([["available", BigInt(-5000)]]);
    expect(entries[0].hidden).toBe(2);
  });

  const cheats: Record<string, [(copy: SealedReceipt) => void, string]> = {
    "a different amount": [(copy) => ((copy.entries[0].parts[1] as { text: string }).text = (copy.entries[0].parts[1] as { text: string }).text.replace("-5000", "-500")), "missing"],
    "a different date": [(copy) => ((copy.entries[0].parts[0] as { text: string }).text = (copy.entries[0].parts[0] as { text: string }).text.replace("1798", "1799")), "missing"],
    "a posting left out": [(copy) => copy.entries[0].parts.pop(), "missing"],
    "a different place": [(copy) => (copy.entries[0].index = 299), "missing"],
    "a bigger log": [(copy) => (copy.checkpoint = copy.checkpoint.replace("\n700\n", "\n701\n")), "signature"],
    "another root": [(copy) => (copy.checkpoint = copy.checkpoint.replace(roots[700], roots[513])), "signature"],
    "no signature": [(copy) => (copy.checkpoint = copy.checkpoint.split("\n\n")[0]), "unreadable"],
    "nothing in it": [(copy) => (copy.entries = []), "unreadable"],
  };
  for (const [name, [cheat, failure]] of Object.entries(cheats)) {
    it(`is refused with ${name}`, async () => {
      const copy = structuredClone(receipt);
      cheat(copy);
      await expect(checkReceipt(copy)).rejects.toMatchObject({ failure });
    });
  }
});

describe("what this device remembers", () => {
  const now = { origin: "a", size: 700, root: roots[700], note: "", key: "k" };
  const proof = async (_: string, earlier: number, size: number) => consistency.find((one) => one.earlier === earlier && one.size === size)!.path;

  it("agrees when the log grew, whichever of the two is newer", async () => {
    const old = { ...now, size: 257, root: roots[257] };
    expect(await checkHistory(now, null, proof)).toBe("first");
    expect(await checkHistory(now, now, proof)).toBe("same");
    expect(await checkHistory(now, old, proof)).toBe("grown");
    expect(await checkHistory(old, now, proof)).toBe("grown");
  });

  it("says so when a new record was started", async () => {
    expect(await checkHistory(now, { ...now, origin: "b" }, proof)).toBe("restarted");
  });

  it("refuses a rewritten past and another key under the same name", async () => {
    await expect(checkHistory(now, { ...now, size: 257, root: changed(roots[257]) }, proof)).rejects.toMatchObject({ failure: "history" });
    await expect(checkHistory(now, { ...now, root: roots[513] }, proof)).rejects.toMatchObject({ failure: "history" });
    await expect(checkHistory(now, { ...now, key: "other" }, proof)).rejects.toMatchObject({ failure: "history" });
  });
});
