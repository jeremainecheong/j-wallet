"use client";

import Link from "next/link";
import { startTransition, useOptimistic } from "react";
import { FILTER } from "@/components/merchant/filter";
import { cn } from "@/lib/utils";

export type Tab = { href: string; label: string; on: boolean; count?: number };

/** The views of a list, above it. The one that is pressed lights up at once, and the list under it follows.
    stay: the page does not go back to its top. */
export function Tabs({ label, items, stay = false, className, tab }: { label: string; items: Tab[]; stay?: boolean; className?: string; tab?: string }) {
  const [lit, light] = useOptimistic(items.findIndex((item) => item.on));
  return (
    <nav aria-label={label} className={cn("-mx-1 flex gap-1 overflow-x-auto px-1 py-1 [scrollbar-width:none] big-text:flex-wrap", className)}>
      {items.map((item, at) => (
        <Link key={item.href} href={item.href} scroll={!stay} onNavigate={() => startTransition(() => light(at))} aria-current={at === lit ? "page" : undefined} className={cn(FILTER, tab)}>
          {item.label}
          {!!item.count && <span className="tabular font-normal">{item.count.toLocaleString("en-US")}</span>}
        </Link>
      ))}
    </nav>
  );
}
