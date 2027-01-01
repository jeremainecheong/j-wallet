"use client";

import type { DemoEvent, DemoRole } from "@/lib/demo/config";
import { Somebody } from "./Somebody";
import { concerns, headline } from "@/lib/demo/feed";
import { formatMoney } from "@/lib/money";
import { cn } from "@/lib/utils";

export const usd = (cents: number) => formatMoney({ amountMinor: String(cents), currency: "USD" });

export function LiveFeed({ events, role, limit = 6 }: { events: DemoEvent[]; role: DemoRole | null; limit?: number }) {
  if (events.length === 0) return <p className="text-vault-muted py-6 text-center text-sm">Quiet for now. Someone will be along in a moment.</p>;
  return (
    <ul>
      {events.slice(0, limit).map((event) => (
        <li key={event.id} className="view-in flex items-center gap-3 py-2">
          <Somebody name={event.kind === "refund" ? event.shop : event.buyer} shop={event.kind === "refund"} className="size-8 text-xs" />
          <span className="min-w-0 flex-1">
            <span className="block truncate text-sm">{headline(event, role)}</span>
            {event.item && <span className="text-vault-muted block truncate text-xs">{event.item}</span>}
          </span>
          <span
            className={cn(
              "tabular text-sm font-medium",
              event.kind === "declined" && "text-vault-muted line-through",
              role && role !== "operator" && !concerns(event, role) && "text-vault-muted",
            )}
          >
            {usd(event.amount)}
          </span>
        </li>
      ))}
    </ul>
  );
}
