import type { TaxAmount, TaxSettings } from "@/lib/tax";

// The till's own endpoints as edge_api answers them. Amounts are in minor units, times in unix seconds.
// tax_rate is the item's own rate, "none", or null for the shop's usual one.
export type TillItem = { id: string; name: string; price: number; archived: boolean; tax_rate?: string | null };
// One device the shop sells on. location is null for a shop without locations.
export type Register = { id: string; name: string; location: string | null; location_name: string | null };
// working_since is set while they are clocked in.
export type Person = { id: string; name: string; working_since: number | null };
export type Till = {
  merchant_name: string;
  currency: string;
  tips: boolean;
  items: TillItem[];
  registers: Register[];
  // Which one this device is. Null while it has to be chosen, and for a shop without any.
  register: string | null;
  // Who can stand here. When there is anybody, selling takes a PIN.
  staff: Person[];
  person: Person | null;
  tax: TaxSettings | null;
  // Whether staff clock in and out here.
  clock: boolean;
};

export type SaleStatus = "waiting" | "opened" | "paying" | "paid" | "cancelled" | "expired";
export type SaleLine = { name: string; price: number; quantity: number };
export type Sale = {
  id: string;
  url: string;
  status: SaleStatus;
  lines: SaleLine[];
  // What the customer pays before a tip, with any tax in it.
  subtotal: number;
  taxes?: TaxAmount[];
  // The tax came on top of the prices of the lines.
  tax_added?: boolean;
  // Null until the customer pressed Pay.
  tip: number | null;
  // What a code took off, already gone from total.
  discount: number;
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
  register: string | null;
  location: { name: string; address: string } | null;
  // What the shop's rewards did, once paid. used is part of total.
  reward: { used: number; earned: number; stamps: number } | null;
};

// Tax the shop adds to its prices, before any code: what the lines leave of the subtotal.
export const taxOnTop = ({ subtotal, lines }: Pick<Sale, "subtotal" | "lines">) => subtotal - lines.reduce((sum, { price, quantity }) => sum + price * quantity, 0);

export type Day = {
  sales: number;
  currency: string;
  // What customers paid. What their rewards covered is in rewards instead.
  taken: number;
  rewards: number;
  // What codes took off. Not in taken either.
  discounts: number;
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
