import type { DemoEvent, DemoRole } from "./config";
import { PERSONAS } from "./config";

const firstName = (name: string) => name.split(" ")[0];

// What happened, in a few words. The amount is shown beside it.
export function headline(event: DemoEvent, role: DemoRole | null): string {
  const you = role === "buyer" ? PERSONAS.buyer.name : null;
  const buyer = firstName(event.buyer);
  switch (event.kind) {
    case "payment":
      return `${buyer} paid ${event.shop}`;
    case "booking":
      return `${buyer} booked with ${event.shop}`;
    case "declined":
      return `${buyer}'s card was declined at ${event.shop}`;
    case "refund":
      return `${event.shop} refunded ${buyer}`;
    case "topup":
      return `${buyer} topped up`;
    case "transfer":
      return event.to === you ? `${buyer} sent you money` : `${buyer} sent ${firstName(event.to ?? "a friend")} money`;
  }
}

// Whether the page someone is looking at would show this event.
export function concerns(event: DemoEvent, role: DemoRole | null): boolean {
  if (role === "merchant") return event.shop === PERSONAS.merchant.name;
  if (role === "buyer") return event.buyer === PERSONAS.buyer.name || event.to === PERSONAS.buyer.name;
  return role === "operator";
}

// Newest first, without repeats, however the answers overlap.
export function merge(seen: DemoEvent[], fresh: DemoEvent[], keep = 30): DemoEvent[] {
  const byId = new Map([...seen, ...fresh].map((event) => [event.id, event]));
  return [...byId.values()].sort((a, b) => b.id - a.id).slice(0, keep);
}
