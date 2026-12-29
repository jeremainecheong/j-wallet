import { restMoney } from "@/lib/merchant/format";
import type { Register, Sale } from "./types";

// "2 × Beeswax candle, Soap" for a list row.
export const linesText = ({ lines }: { lines: { name: string; quantity: number }[] }) => lines.map(({ name, quantity }) => (quantity > 1 ? `${quantity} × ${name}` : name)).join(", ");

export function refundState({ refunded, total }: Pick<Sale, "refunded" | "total">): "refunded" | "part_refunded" | null {
  if (refunded <= 0) return null;
  return refunded >= total ? "refunded" : "part_refunded";
}

// What rewards did to a paid sale, for the person at the till. Null when there is nothing to say.
export function rewardText({ reward, total, currency }: Pick<Sale, "reward" | "total" | "currency">): string | null {
  if (!reward) return null;
  if (reward.used >= total) return "Their reward covered all of it.";
  if (reward.used > 0) return `${restMoney(reward.used, currency)} of it was their reward. They paid ${restMoney(total - reward.used, currency)}.`;
  if (reward.stamps > 0) return reward.earned > 0 ? "Their card is full, so their next visit is on you." : "They earned a stamp.";
  return reward.earned > 0 ? `They got ${restMoney(reward.earned, currency)} back to spend here.` : null;
}

// "Wren, Harbour" under a sale in a list. Undefined when the shop keeps track of neither.
export const takenText = ({ taken_by, location }: Pick<Sale, "taken_by" | "location">): string | undefined =>
  [taken_by && `Taken by ${taken_by}`, location && `at ${location.name}`].filter(Boolean).join(" ") || undefined;

// "Harbour, Till 1", or only the till for a shop without locations.
export const registerName = ({ name, location_name }: Pick<Register, "name" | "location_name">) => (location_name ? `${location_name}, ${name}` : name);
