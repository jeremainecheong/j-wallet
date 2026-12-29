import type { Product } from "@/lib/products/types";

// The till's own endpoints as edge_api answers them. Amounts are in minor units, times in unix seconds.
export type Till = { merchant_name: string; currency: string; tips: boolean; items: Product[] };

export type SaleStatus = "waiting" | "opened" | "paying" | "paid" | "cancelled" | "expired";
// detail is what the customer chose: "Large, Oat milk".
export type SaleLine = { name: string; detail?: string | null; price: number; quantity: number };
export type Sale = {
  id: string;
  url: string;
  status: SaleStatus;
  lines: SaleLine[];
  subtotal: number;
  // Null until the customer pressed Pay.
  tip: number | null;
  total: number;
  currency: string;
  // What the customer's phone shows once they have paid.
  confirmation: string;
  order: string | null;
  created: number;
  expires: number;
  paid: number | null;
  paid_with: "balance" | "card" | "split" | null;
  refunded: number;
  taken_by: string | null;
  // What the shop's rewards did, once paid. used is part of total.
  reward: { used: number; earned: number; stamps: number } | null;
};

export type Day = {
  sales: number;
  currency: string;
  // What customers paid. What their rewards covered is in rewards instead.
  taken: number;
  rewards: number;
  tips: number;
  refunded: number;
  fees: number;
  from_balance: number;
  from_card: number;
  // What was taken in each hour of the day.
  hours: number[];
  items: { name: string; quantity: number; amount: number }[];
  people: { name: string | null; sales: number; amount: number; tips: number }[];
};

export const PAID_WITH = { balance: "jwallet balance", card: "Card", split: "Balance and card" } as const;
