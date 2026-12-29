// How far an order is, in the customer's words. Free of React so it can be tested on its own.
import type { StoreOrder } from "@/graphql/store";
import { clock, inline, minutesUntil, moment } from "./times";

export const STEPS = ["Order received", "Being made", "Ready"] as const;

type Followed = Pick<StoreOrder, "state" | "readyBy" | "readyAt" | "closedAt" | "cancelledBy" | "merchantName" | "timeZone">;

// How many of the steps are done. The last one that is counts as where it is now.
export const stepsDone = ({ state }: Pick<StoreOrder, "state">) => ({ NEW: 1, PREPARING: 2, READY: 3, COLLECTED: 3 })[state as "NEW"] ?? 0;

export const waiting = ({ state }: Pick<StoreOrder, "state">) => state === "NEW" || state === "PREPARING" || state === "READY";
export const paid = ({ state }: Pick<StoreOrder, "state">) => !["UNPAID", "PAYING", "EXPIRED"].includes(state);
export const over = ({ state }: Pick<StoreOrder, "state">) => state === "COLLECTED" || state === "CANCELLED" || state === "EXPIRED";

const LONG_WAIT = 60;

// "In about 12 minutes", or the time when that is further off. Never a promise that already passed.
function due({ readyBy, timeZone }: Followed, now: string): string {
  const minutes = minutesUntil(readyBy, now);
  if (minutes <= 0) return "Any moment now.";
  if (minutes === 1) return "In about a minute.";
  if (minutes < LONG_WAIT) return `In about ${minutes} minutes, at ${clock(readyBy, timeZone)}.`;
  return `For ${inline(moment(readyBy, timeZone, now))}.`;
}

export function headline(order: Followed, now: string): { title: string; text: string } {
  const { state, merchantName, timeZone, closedAt, cancelledBy } = order;
  switch (state) {
    case "UNPAID":
      return { title: "Not paid yet", text: `${merchantName} starts once it is paid.` };
    case "PAYING":
      return { title: "Checking your payment", text: "This takes a few seconds." };
    case "EXPIRED":
      return { title: "This order ran out", text: "It was not paid in time, so you were not charged. You can order again." };
    case "NEW":
      return { title: `${merchantName} has your order`, text: due(order, now) };
    case "PREPARING":
      return { title: "They are making it", text: due(order, now) };
    case "READY":
      return { title: "Ready for you", text: "Say your number or your name at the counter." };
    case "COLLECTED":
      return { title: "Enjoy it", text: closedAt ? `Picked up ${inline(moment(closedAt, timeZone, now))}.` : "Picked up." };
    case "CANCELLED":
      return { title: "Order cancelled", text: cancelledBy === "SHOP" ? `${merchantName} could not make it. Your money is on its way back.` : "Your money is on its way back." };
  }
}

// How long until the page asks again. Someone paying is watching; someone with a time tomorrow is not.
export function askAgainMs(order: Pick<StoreOrder, "state" | "readyBy">, now: string): number | null {
  if (over(order)) return null;
  if (!paid(order)) return 2500;
  return minutesUntil(order.readyBy, now) > LONG_WAIT ? 30_000 : 5000;
}
