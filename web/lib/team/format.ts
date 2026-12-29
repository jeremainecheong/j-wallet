import type { HistoryEvent, Role } from "./types";
import { roleLabel } from "./roles";
import { shortId } from "@/lib/merchant/format";

const MINUTE = 60;
const HOUR = 60 * MINUTE;
const DAY = 24 * HOUR;

export const nowUnix = () => Math.floor(Date.now() / 1000);

export function plural(count: number, noun: string): string {
  return `${count} ${noun}${count === 1 ? "" : "s"}`;
}

// "5 minutes ago"; dates once it is over a month.
export function ago(unix: number | null, now: number): string {
  if (!unix) return "Never";
  const seconds = Math.max(0, now - unix);
  if (seconds < 2 * MINUTE) return "Just now";
  if (seconds < HOUR) return `${plural(Math.floor(seconds / MINUTE), "minute")} ago`;
  if (seconds < DAY) return `${plural(Math.floor(seconds / HOUR), "hour")} ago`;
  if (seconds < 30 * DAY) return `${plural(Math.floor(seconds / DAY), "day")} ago`;
  return day(unix);
}

// "in 3 days", for things that end.
export function until(unix: number, now: number): string {
  const seconds = unix - now;
  if (seconds <= MINUTE) return "in a moment";
  if (seconds < HOUR) return `in ${plural(Math.round(seconds / MINUTE), "minute")}`;
  if (seconds < 2 * DAY) return `in ${plural(Math.round(seconds / HOUR), "hour")}`;
  return `in ${plural(Math.round(seconds / DAY), "day")}`;
}

export function day(unix: number): string {
  return new Date(unix * 1000).toLocaleDateString("en-US", { dateStyle: "medium", timeZone: "UTC" });
}

const BROWSERS: [RegExp, string][] = [
  [/Edg\//, "Edge"],
  [/OPR\//, "Opera"],
  [/Firefox\/|FxiOS\//, "Firefox"],
  [/Chrome\/|CriOS\//, "Chrome"],
  [/Safari\//, "Safari"],
];
const SYSTEMS: [RegExp, string][] = [
  [/iPhone/, "iPhone"],
  [/iPad/, "iPad"],
  [/Android/, "Android"],
  [/Mac OS X|Macintosh/, "Mac"],
  [/Windows/, "Windows"],
  [/CrOS/, "Chromebook"],
  [/Linux/, "Linux"],
];

export function deviceName(userAgent: string): string {
  const find = (list: [RegExp, string][]) => list.find(([pattern]) => pattern.test(userAgent))?.[1];
  const browser = find(BROWSERS);
  const system = find(SYSTEMS);
  if (browser && system) return `${browser} on ${system}`;
  return browser ?? system ?? "Unknown device";
}

const SENTENCES: Record<string, string> = {
  "organisation.created": "opened the business",
  "invite.revoked": "withdrew the invite for {target}",
  "member.left": "left the team",
  "member.removed": "removed {target} from the team",
  "api_key.revoked": "revoked the key {target}",
  "order.created": "created order {id}",
  "order.paid": "took payment for order {id}",
  "order.captured": "captured order {id}",
  "order.voided": "voided order {id}",
  "refund.created": "refunded order {id}",
  "dispute.updated": "updated the evidence on dispute {id}",
  "dispute.accepted": "accepted dispute {id}",
  "webhook.created": "added a webhook endpoint",
  "webhook.disabled": "turned off a webhook endpoint",
  "webhook.resent": "sent a webhook event again",
  "tax.changed": "changed the shop's sales tax",
  "books.changed": "changed the accounts for {target}",
  "time_zone.changed": "set the shop's time zone to {target}",
  "till.changed": "changed whether the till takes tips",
  "till_item.created": "added an item to the till",
  "till_item.changed": "changed an item on the till",
  "till_item.removed": "took an item off the till",
  "billing.plan_requested": "asked to move to the {target} plan",
  "billing.portal_opened": "opened the card and invoice page",
  "store.changed": "changed the online store",
  "store_order.cancelled": "cancelled and refunded an online order",
  "location.opened": "opened the location {target}",
  "location.changed": "changed the location {target}",
  "location.closed": "closed the location {target}",
  "till.opened": "added the till {target}",
  "till.renamed": "changed the till {target}",
  "till.closed": "took away the till {target}",
  "staff.added": "added {target} to the till staff",
  "staff.changed": "changed {target} on the till staff",
  "staff.pin_changed": "gave {target} a new PIN",
  "staff.removed": "took {target} off the till staff",
  "staff.rules_changed": "changed how staff clock in and share tips",
  "shift.added": "added a shift for {target}",
  "shift.changed": "corrected a shift of {target}",
  "shift.removed": "took away a shift of {target}",
  "rewards.changed": "set the shop's rewards",
  "rewards.stopped": "stopped the shop's rewards",
  "deal.created": "put the deal {target} on offer",
  "deal.stopped": "stopped the deal {target}",
  "gift_cards.on": "started selling gift cards",
  "gift_cards.off": "stopped selling gift cards",
  "protection.changed": "set how careful payments are checked to {target}",
  "discount.created": "started the discount code {target}",
  "discount.stopped": "stopped the discount code {target}",
  "payout.requested": "asked for payout {id}",
  "payout.schedule_changed": "changed when payouts go out",
  "business.verification_opened": "opened business verification",
};

// What happened, to follow the person's name.
export function describeEvent({ action, target, detail }: Pick<HistoryEvent, "action" | "target" | "detail">): string {
  const role = (value: unknown) => roleLabel(String(value ?? "").toLowerCase() as Role).toLowerCase();
  const places = (value: unknown) => (Array.isArray(value) && value.length ? ` at ${value.join(", ")}` : "");
  switch (action) {
    case "organisation.renamed":
      return `renamed the business to ${detail.name}`;
    case "member.invited":
      return `invited ${target} as ${role(detail.role)}${places(detail.locations)}`;
    case "member.joined":
      return `joined as ${role(detail.role)}`;
    case "member.role_changed":
      return `changed ${target} from ${role(detail.from)} to ${role(detail.to)}${places(detail.locations)}`;
    case "member.locations_changed":
      return Array.isArray(detail.locations) ? `keeps ${target} to ${detail.locations.join(", ")}` : `lets ${target} work at every location`;
    case "api_key.created":
      return `created the key ${target}`;
    case "api_key.rolled":
      return Number(detail.grace_seconds) > 0
        ? `replaced the key ${target}; the old one kept working for ${duration(Number(detail.grace_seconds))}`
        : `replaced the key ${target} and stopped the old one`;
  }
  const sentence = SENTENCES[action];
  if (!sentence) return action.replace(/[._]/g, " ");
  return sentence.replace("{target}", target).replace("{id}", shortId(target));
}

export function duration(seconds: number): string {
  if (seconds < DAY) return plural(Math.round(seconds / HOUR), "hour");
  return plural(Math.round(seconds / DAY), "day");
}
