"use client";

import Link from "next/link";
import { showInStrip } from "@/components/shell/ConsoleNav";
import { useHere } from "@/components/shell/useHere";
import { useNewOrders } from "@/lib/store/useQueue";
import { cn } from "@/lib/utils";

export type TillTab = { href: string; label: string };

// shop: whose online orders to count beside their tab.
export function TillNav({ tabs, shop }: { tabs: TillTab[]; shop: string }) {
  const pathname = useHere();
  const waiting = useNewOrders(shop);
  return (
    <nav aria-label="Till" className="-mx-1 flex gap-1 overflow-x-auto px-1 py-1 [scrollbar-width:none]">
      {tabs.map(({ href, label }) => {
        const here = href === "/till" ? pathname === href : pathname.startsWith(href);
        return (
        <Link
          key={href}
          href={href}
          ref={here ? showInStrip : undefined}
          aria-current={here ? "page" : undefined}
          className={cn(
            "focus-visible:ring-ring/60 text-vault-muted hover:text-vault-foreground flex shrink-0 items-center gap-2 rounded-full px-4 py-2 text-sm font-medium transition-colors outline-none focus-visible:ring-[3px] sm:max-xl:px-3.5",
            here && "bg-gold text-gold-foreground hover:text-gold-foreground",
          )}
        >
          {label}
          {href === "/till/orders" && waiting > 0 && (
            <span key={waiting} className={cn("tabular pop-in -my-1 grid h-[1.67em] min-w-[1.67em] place-items-center rounded-full px-1.5 text-xs font-semibold", here ? "bg-gold-foreground text-gold" : "bg-gold text-gold-foreground")}>
              {waiting}
              <span className="sr-only"> to start</span>
            </span>
          )}
        </Link>
        );
      })}
    </nav>
  );
}
