// A shop's customers and messages as the dashboard's API returns them. Times are ISO 8601, amounts integer minor units.
import type { Amount } from "@/lib/billing/types";

export const GROUPS = ["regular", "new", "occasional", "lapsed"] as const;
export type Group = (typeof GROUPS)[number];
export type GroupCounts = { count: number; agreed: number; reachable: number };
export type Groups = Partial<Record<Group, GroupCounts>>;

export type Customer = {
  id: string;
  /** What to call someone who has not shared who they are. */
  code: string;
  /** Null until they share it, and for a team member who may not see it. */
  name: string | null;
  email: string | null;
  group: Group;
  visits: number;
  spent: Amount;
  first_visit_at: string;
  last_visit_at: string;
  shared: boolean;
  /** They agreed to hear from the shop. */
  messages: boolean;
  /** Agreed, and not written to in the last week. */
  reachable: boolean;
};

/** Whether people who came once came again, on a later day within BACK_DAYS. */
export type FirstVisits = {
  /** First visits 30 to 120 days ago, and the 90 days before those. */
  people: number;
  back: number;
  people_before: number;
  back_before: number;
  /** Null while no message goes out after a first visit. */
  reminder_after_days: number | null;
  /** The last 6, oldest first. Settled once everybody in it had their days. */
  months: { starts_on: string; people: number; back: number; settled: boolean }[];
};

export type CustomerPage = {
  customers: Customer[];
  has_more: boolean;
  total: number;
  groups: Groups;
  lapsed_days: number;
  /** Customers in the last 30 days. */
  month: number;
  /** The last 12, oldest first. */
  weeks: { starts_on: string; customers: number; returning: number }[];
  first_visits: FirstVisits;
  /** False while a shop's older orders are still being counted. */
  complete: boolean;
  /** Whether this team member may see names, emails and notes. */
  contacts: boolean;
};

/** One order of theirs. paid is new money: without a reward, or what they had paid ahead. */
export type Visit = {
  order_id: string;
  at: string;
  /** What they bought, null where the order names nothing. */
  reference: string | null;
  paid: Amount;
  /** Of paid. */
  returned_minor: number;
  /** The whole price, how much of it was paid ahead and how much of it was refunded, in paid's currency. */
  price_minor: number;
  prepaid_minor: number;
  refunded_minor: number;
};

export type CustomerDetail = {
  customer: Customer;
  lapsed_days: number;
  contacts: boolean;
  /** The latest, newest first. */
  visits: Visit[];
  notes: { id: string; body: string; written_by: string | null; created_at: string }[];
  messages: { id: string; title: string; body: string; automatic: boolean; sent_at: string; followed: boolean }[];
};

/** What sets off a message that goes out by itself. */
export const MOMENTS = ["first", "lapsed", "visits"] as const;
export type Moment = (typeof MOMENTS)[number];
export type Audience = Group | "all" | "one" | Moment;

export type Campaign = {
  id: string;
  automatic: boolean;
  audience: Audience;
  after_visits: number | null;
  /** After a first visit. */
  after_days: number | null;
  /** Each customer reads what reward they have waiting. */
  shows_reward: boolean;
  customer_id: string | null;
  title: string;
  body: string;
  payment_link_id: string | null;
  status: "sending" | "on" | "done";
  sent: number;
  came_back: number;
  sales: Amount;
  created_at: string;
  last_sent_at: string | null;
};

export type CampaignReport = { campaigns: Campaign[]; groups: Groups; lapsed_days: number };

/** What a page may ask to write: to a group, to one person, or a message that goes out by itself. */
export type Draft = { kind: "group"; to: Group | "all" } | { kind: "one"; id: string; name: string | null } | { kind: "automatic"; moment: Moment };

export const TITLE_MAX = 60;
export const BODY_MAX = 400;
export const REST_DAYS = 7;
export const FOLLOW_DAYS = 14;
export const BACK_DAYS = 30;

export const GROUP_LABEL: Record<Group, string> = { regular: "Regular", new: "New", occasional: "Occasional", lapsed: "Lapsed" };
export const GROUP_TAB: Record<Group, string> = { regular: "Regulars", new: "New", occasional: "Occasional", lapsed: "Lapsed" };

export const isGroup = (value: string | undefined): value is Group => GROUPS.includes(value as Group);
export const seconds = (iso: string) => Math.floor(Date.parse(iso) / 1000);
export const plural = (count: number, one: string, many = `${one}s`) => `${count.toLocaleString("en-US")} ${count === 1 ? one : many}`;
export const isMoment = (value: unknown): value is Moment => MOMENTS.includes(value as Moment);
export const percent = (part: number, of: number) => `${Math.round((part / of) * 100)}%`;
export const customerName = (customer: Pick<Customer, "name" | "email" | "code">) => customer.name ?? customer.email ?? `Customer ${customer.code}`;

export function sumGroups(groups: Groups, what: keyof GroupCounts, group: Group | "all" = "all"): number {
  return group === "all" ? GROUPS.reduce((sum, name) => sum + (groups[name]?.[what] ?? 0), 0) : (groups[group]?.[what] ?? 0);
}

/** What each group means, with this shop's own number of days. */
export function groupMeaning(group: Group, lapsedDays: number): string {
  if (group === "regular") return `At least four visits, usually no more than ${lapsedDays} days apart.`;
  if (group === "new") return "One visit so far.";
  if (group === "occasional") return "Came back, but not often yet.";
  return `Not seen for ${lapsedDays} days or more.`;
}

/** "Every 6 days": how often somebody comes, once there is something to go by. */
export function howOften({ visits, first_visit_at, last_visit_at }: Pick<Customer, "visits" | "first_visit_at" | "last_visit_at">): string {
  if (visits < 2) return "One visit";
  const days = Math.round((Date.parse(last_visit_at) - Date.parse(first_visit_at)) / 86_400_000 / (visits - 1));
  if (days < 1) return "Most days";
  return days === 1 ? "Every day" : `Every ${days} days`;
}

/** How a visit was paid, or that the money went back: refunded, or taken by a lost dispute, which is no refund. */
export function visitStatus({ paid, price_minor, prepaid_minor, refunded_minor, returned_minor }: Visit): { status: string; label: string } {
  if (refunded_minor > 0 || returned_minor > 0) {
    const all = refunded_minor >= price_minor || (prepaid_minor === 0 && returned_minor >= paid.amount_minor);
    return { status: "refunded", label: all ? "Returned" : "Partly returned" };
  }
  return { status: "paid", label: prepaid_minor > 0 && prepaid_minor >= price_minor ? "Paid ahead" : "Paid" };
}

export function audienceText({ audience, after_visits, after_days }: Pick<Campaign, "audience" | "after_visits" | "after_days">): string {
  if (audience === "all") return "Everyone who agreed";
  if (audience === "one") return "One customer";
  if (audience === "visits") return `After ${after_visits} visits`;
  if (audience === "first") return `${after_days} days after a first visit`;
  return GROUP_TAB[audience];
}

/** The newest version of the message for this moment that is still on. */
export const running = (campaigns: Campaign[], moment: Moment) =>
  campaigns.find((campaign) => campaign.automatic && campaign.audience === moment && campaign.status === "on") ?? null;

// The API refuses these too. Said here as it is typed, before a send is lost to it.
export function trouble(title: string, body: string): string | null {
  if (!title.trim()) return "Give it a title.";
  if (!body.trim()) return "Write a few words.";
  if (/:\/\/|\bwww\.|[\p{L}\p{N}_-]\.(?:\p{Ll}{2,}|\p{Lu}{2,})(?!\p{L})/u.test(`${title} ${body}`)) {
    return "Messages cannot contain web addresses. Add a payment link as the button instead.";
  }
  return null;
}

export const OPENERS: { id: string; label: string; title: string; body: (shop: string) => string }[] = [
  { id: "again", label: "Come again", title: "It was good to meet you", body: (shop) => `Thank you for coming to ${shop}. We would love to see you again, and next time we will remember your face.` },
  { id: "miss", label: "We miss you", title: "It has been a while", body: (shop) => `We have not seen you at ${shop} lately, and we would like to. Come by this week and say hello.` },
  { id: "thanks", label: "Thank you", title: "Thank you for coming back", body: (shop) => `You are one of the people who keep ${shop} going. Thank you. See you next time.` },
  { id: "news", label: "Something new", title: "Something new this week", body: (shop) => `There is something new at ${shop}, and we wanted you to hear it first.` },
];

/** What the customer list shows, kept in its address. */
export type View = { group: Group | null; q: string; sort: "recent" | "spent" | "visits" };

export function customersUrl({ group, q, sort }: View, page = 1): string {
  const query = new URLSearchParams();
  if (group) query.set("group", group);
  if (q) query.set("q", q);
  if (sort !== "recent") query.set("sort", sort);
  if (page > 1) query.set("page", String(page));
  return `/dashboard/customers${query.size ? `?${query}` : ""}`;
}
