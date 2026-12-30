import { formatMoney } from "@/lib/money";
import type { Compared } from "./check";
import type { Entry, Failure } from "./proof";

// One line of a receipt: what moved, as written down when it happened.
export function line({ journal, postings }: Entry): { what: string; amount: string } {
  const sum = postings.reduce((all, { amount }) => all + amount, BigInt(0));
  const amount = formatMoney({ amountMinor: String(sum < BigInt(0) ? -sum : sum), currency: postings[0].currency });
  const what = /refund|taken_back/.test(journal.kind)
    ? "Refunded"
    : /payment|capture|prepaid_spent/.test(journal.kind)
      ? "Paid"
      : sum < BigInt(0)
        ? "Went out"
        : "Came in";
  return { what, amount };
}

export const count = (number: number) => number.toLocaleString("en-US");

export function historyWords({ history, reason, before }: Compared): string {
  if (history === "first") return "First look from this device. It now remembers the record, and will notice if anything in it ever changes.";
  if (history === "restarted") return `We started a new record since you last looked: ${reason} This device now follows the new one.`;
  return `All ${count(before!.size)} entries this device saw before are still there, unchanged.`;
}

export const FAILED: Record<Failure, { title: string; text: string }> = {
  unreadable: { title: "We could not read this", text: "The proof is damaged, or newer than this page. Reload the page and try again." },
  signature: { title: "This is not signed by us", text: "The signature does not fit the record. Do not trust what this page says about the payment." },
  missing: { title: "This payment is not in the record", text: "What we show you is not what was sealed. Save the proof and ask us about it." },
  history: { title: "The record has changed", text: "It is not the one this device saw before. Keep what this device remembers: it is the evidence." },
};
