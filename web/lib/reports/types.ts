// A shop's sales report, as the dashboard's API returns it. Amounts are in minor units and costs are positive:
// kept = sales - refunds - rewards - fees - disputes - prepaid + other.
export type Figures = {
  orders: number;
  sales: number;
  refunds: number;
  rewards: number;
  fees: number;
  disputes: number;
  prepaid: number;
  other: number;
  kept: number;
  payouts: number;
  // The part of payouts that was the fee of an instant one.
  payout_fees: number;
};
export type Totals = Figures & { tax: number; tips: number; shipping: number };
export type Keyed = Figures & { key: string };
export type SoldItem = { name: string; detail: string; product: string | null; quantity: number; amount: number; tax: number };
export type TaxLine = { name: string; percent_ppm: number; sales: number; tax: number; refunds: number; tax_refunded: number };
export type Bucket = "hour" | "day" | "week" | "month";

export type SalesReport = {
  from: string;
  to: string;
  today: string;
  time_zone: string;
  bucket: Bucket;
  currency: string;
  currencies: string[];
  totals: Totals;
  before: { from: string; to: string; totals: Totals; times: Keyed[] } | null;
  times: Keyed[];
  methods: Keyed[];
  channels: Keyed[];
  locations: Keyed[];
  // By "weekday hour", Monday as 1.
  week: { key: string; orders: number; sales: number }[];
  items: SoldItem[];
  item_count: number;
  taxes: TaxLine[];
};

export type Entry = {
  id: string;
  at: string;
  type: string;
  paid_with: string | null;
  channel: string;
  location: string | null;
  currency: string;
  order: string | null;
  merchant_reference: string;
  gross: number;
  fee: number;
  reward: number;
  prepaid: number;
  net: number;
};
export type EntryPage = { data: Entry[]; next: string | null; time_zone: string };

export type Calendar = { time_zone: string; today: string };

// What was held for the shop before the days and after them, by where it was. opening + kept - payouts = closing.
export type Held = { purpose: string; opening: number; closing: number };
export type Statement = SalesReport & { opening: number; closing: number; accounts: Held[] };

// An entry for the shop's books. Its lines add up to zero; a debit is above it.
export type JournalLine = { account: string; name: string; amount: number };
export type JournalEntry = { day: string; lines: JournalLine[] };
export type Journal = { currency: string; data: JournalEntry[] };
export type Program = "xero" | "quickbooks";
// saved: the shop has said so. Until then these are the names the program starts out with.
export type Books = { program: Program; accounts: Record<string, string>; untaxed: string; saved: boolean };

export type ReportEmails = { every: ("day" | "week" | "month")[]; address: string };
