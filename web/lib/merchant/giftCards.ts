// The gift cards a shop sells, as the dashboard's API returns them. Amounts are integer minor units.
import type { Amount } from "@/lib/billing/types";
import { restMoney } from "./format";

export type SoldCard = {
  order_id: string;
  last4: string;
  value: number;
  left: number;
  status: "ACTIVE" | "FROZEN" | "CANCELLED";
  /** Somebody saved it to their wallet. */
  claimed: boolean;
  /** Unix seconds. */
  created: number;
};

export type GiftShopSettings = { enabled: boolean; code: string | null; currency: string };
export type GiftCardsReport = GiftShopSettings & { sold: number; taken: Amount; unspent: Amount; cards: SoldCard[] };

// How a sold card stands: a badge, and what is left on it.
export function standing({ status, value, left }: Pick<SoldCard, "status" | "value" | "left">, currency: string): { status: string; label: string; text: string } {
  if (status === "CANCELLED") return { status: "voided", label: "Cancelled", text: "Nothing left" };
  if (status === "FROZEN") return { status: "pending", label: "On hold", text: `${restMoney(left, currency)} left` };
  if (left === 0) return { status: "ended", label: "Spent", text: "All spent" };
  return { status: "active", label: left === value ? "Not used yet" : "In use", text: `${restMoney(left, currency)} left` };
}
