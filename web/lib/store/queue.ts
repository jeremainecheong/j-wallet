// The staff's view of online orders. Free of React so it can be tested on its own.
import type { QueueOrder, Stage } from "./types";

export const STAGES = ["new", "preparing", "ready"] as const satisfies Stage[];
export type OpenStage = (typeof STAGES)[number];
export const STAGE_TITLE: Record<OpenStage, string> = { new: "New", preparing: "Making", ready: "Ready" };
// What the one big button does.
export const NEXT: Record<OpenStage, { stage: Stage; label: string }> = {
  new: { stage: "preparing", label: "Start" },
  preparing: { stage: "ready", label: "Ready" },
  ready: { stage: "collected", label: "Hand over" },
};
const BEFORE: Partial<Record<Stage, Stage>> = { preparing: "new", ready: "preparing", collected: "ready" };
export const before = (stage: Stage) => BEFORE[stage] ?? null;

export const inStage = (orders: QueueOrder[], stage: OpenStage) => orders.filter((order) => order.state === stage);

// The ones nobody at this till has seen yet.
export const arrived = (seen: ReadonlySet<string>, orders: QueueOrder[]) => orders.filter((order) => order.state === "new" && !seen.has(order.id));

const SOON = 45;
// When it is due, against now in seconds. late: past its time and not ready.
export function dueIn(order: Pick<QueueOrder, "ready_by" | "state">, now: number): { text: string | null; late: boolean } {
  const minutes = Math.ceil((order.ready_by - now) / 60);
  if (order.state === "ready") return { text: null, late: false };
  if (minutes < 0) return { text: `${-minutes} min late`, late: true };
  if (minutes === 0) return { text: "Due now", late: false };
  return { text: minutes <= SOON ? `In ${minutes} min` : null, late: false };
}

export const pieces = (order: Pick<QueueOrder, "lines">) => order.lines.reduce((sum, { quantity }) => sum + quantity, 0);
