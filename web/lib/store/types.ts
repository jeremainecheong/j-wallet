// The online store as its shop sees it, from edge_api's /till endpoints. Amounts are in minor units, times in unix seconds.
import type { SaleLine } from "@/lib/till/types";

// Minutes after midnight, on the shop's clock.
export type Range = { day: string; opens: number; closes: number };

export type StoreSettings = {
  slug: string;
  url: string;
  published: boolean;
  about: string;
  address: string;
  pickup_note: string;
  photo: string | null;
  location: string | null;
  hours: Range[];
  // "2027-01-31"
  closed_dates: string[];
  prep_minutes: number;
  slot_minutes: number;
  // Null for no limit.
  slot_limit: number | null;
  days_ahead: number;
  paused_until: number | null;
  time_zone: string;
};

export type Stage = "new" | "preparing" | "ready" | "collected";
export type QueueOrder = {
  id: string;
  number: string;
  customer: string;
  note: string;
  state: Stage | "cancelled";
  lines: SaleLine[];
  total: number;
  discount: number;
  refunded: number;
  currency: string;
  asap: boolean;
  ready_by: number;
  created: number;
  paid: number | null;
  started: number | null;
  ready: number | null;
  closed: number | null;
  cancelled_by: "shop" | "customer" | null;
  // The payment behind it.
  order: string;
  url: string;
};
// store is null for a shop that never set one up.
export type Queue = { store: StoreSettings | null; orders: QueueOrder[] };
