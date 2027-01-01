"use client";

import Link from "next/link";
import { useState } from "react";
import { Section, TextButton } from "@/app/(buyer)/wallet/parts";
import { ShopMark } from "@/components/brand/ShopMark";
import { ChevronRight } from "@/components/icons";
import type { Subscription } from "@/graphql/subscriptions";
import { formatMoney } from "@/lib/money";
import { nextText } from "@/lib/subscriptions";
import { cn } from "@/lib/utils";

const SHOWN = 3;

// What renews by itself, with what needs the buyer first.
export function YourSubscriptions({ subscriptions }: { subscriptions: Subscription[] }) {
  const [all, setAll] = useState(false);
  const now = new Date();
  const sorted = [...subscriptions].sort((a, b) => Number(b.status === "PAST_DUE") - Number(a.status === "PAST_DUE"));
  const shown = all ? sorted : sorted.slice(0, SHOWN);
  return (
    <Section
      title="Subscriptions"
      action={sorted.length > SHOWN ? <TextButton onClick={() => setAll(!all)}>{all ? "Show less" : `See all ${sorted.length}`}</TextButton> : null}
    >
      <ul className="surface divide-y overflow-hidden" data-testid="your-subscriptions">
        {shown.map((sub) => (
          <li key={sub.id}>
            <Link
              href={`/subscriptions/${sub.id}`}
              className="hover:bg-accent/40 focus-visible:ring-ring/50 flex min-h-16 items-center gap-3 px-4 py-3 outline-none focus-visible:ring-[3px] focus-visible:ring-inset"
            >
              <ShopMark name={sub.merchantName} />
              <span className="min-w-0 flex-1 text-sm">
                <span className="block truncate font-medium">{sub.plan.name}</span>
                <span className={cn("block truncate", sub.status === "PAST_DUE" ? "text-destructive" : "text-muted-foreground")}>{nextText(sub, now)}</span>
              </span>
              <span className="tabular text-sm font-semibold">{formatMoney(sub.plan.price)}</span>
              <ChevronRight className="text-muted-foreground size-5 shrink-0" aria-hidden />
            </Link>
          </li>
        ))}
      </ul>
    </Section>
  );
}
