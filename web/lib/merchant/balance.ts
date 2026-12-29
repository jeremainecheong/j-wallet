import type { Balance } from "./api";

export type BucketKey = "available" | "pending" | "held" | "reserved";

export type BucketView = {
  key: BucketKey;
  label: string;
  hint: string;
  // Minor units, always >= 0. `owed` says the bucket is below zero.
  amount: bigint;
  owed: boolean;
};

const BUCKETS: { key: BucketKey; label: string; hint: string }[] = [
  { key: "available", label: "Available", hint: "Goes out in the next payout" },
  { key: "pending", label: "Pending", hint: "Paid by buyers, clearing now" },
  { key: "held", label: "Held", hint: "Set aside until a dispute is settled" },
  { key: "reserved", label: "Reserved", hint: "Kept a while in case of refunds" },
];

const OWED_HINT = "Fees or dispute losses bigger than your pending money. New payments pay this down before anything becomes available.";

// A bucket below zero means the merchant owes the platform (a dispute fee or a
// loss larger than what was pending). It is not an error, so show it as an
// amount owed rather than a minus sign.
export function balanceView(balance: Balance): { buckets: BucketView[]; total: bigint; totalOwed: boolean } {
  const buckets = BUCKETS.map((b) => {
    const value = BigInt(balance[b.key]);
    const owed = value < BigInt(0);
    return {
      ...b,
      label: owed ? `${b.label} (owed)` : b.label,
      hint: owed ? OWED_HINT : b.hint,
      amount: owed ? -value : value,
      owed,
    };
  });
  const total = BigInt(balance.total);
  return { buckets, total: total < BigInt(0) ? -total : total, totalOwed: total < BigInt(0) };
}

// Share of the bar for each bucket, in percent. Owed buckets take no space.
export function barShares(buckets: BucketView[]): number[] {
  const sum = buckets.reduce((acc, b) => (b.owed ? acc : acc + b.amount), BigInt(0));
  if (sum === BigInt(0)) return buckets.map(() => 0);
  return buckets.map((b) => (b.owed ? 0 : Number((b.amount * BigInt(10_000)) / sum) / 100));
}
