// The money a shop sees as set aside, in as few lines as it takes to explain it.
import type { Hold } from "./api";
import { holdReason } from "./words";

export type SetAside = {
  key: string;
  reason: string;
  /** Where to read more, if there is such a page. */
  href?: string;
  /** In minor units. */
  amount: string;
  currency: string;
  /** How many amounts this is made of. */
  parts: number;
  /** When the first of them is the shop's again. Null while nobody can say. */
  from: number | null;
};

const CHECKED = "risk.review";

/** A line for each dispute, which has a page of its own, and one line for everything else kept back for the same reason. */
export function setAside(holds: Hold[]): SetAside[] {
  const lines = new Map<string, Hold[]>();
  for (const hold of holds) {
    const key = hold.source_type === "cases.dispute" && hold.source ? hold.source : [hold.kind, hold.reason, hold.currency].join(" ");
    lines.set(key, [...(lines.get(key) ?? []), hold]);
  }
  return [...lines].map(([key, same]) => {
    const [{ source_type, source, currency }] = same;
    const dates = same.flatMap(({ release_after }) => release_after ?? []);
    return {
      key,
      reason: source_type === CHECKED && same.length > 1 ? `${same.length} payments being checked` : holdReason(same[0]),
      href: source_type === CHECKED ? "/dashboard/protection" : key === source ? `/dashboard/disputes/${source}` : undefined,
      amount: same.reduce((sum, { amount }) => sum + BigInt(amount), BigInt(0)).toString(),
      currency,
      parts: same.length,
      from: dates.length === same.length ? Math.min(...dates) : null,
    };
  });
}
