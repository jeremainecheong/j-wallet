"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { cn } from "@/lib/utils";

export type TillTab = { href: string; label: string };

export function TillNav({ tabs }: { tabs: TillTab[] }) {
  const pathname = usePathname();
  return (
    <nav aria-label="Till" className="-mx-1 flex gap-1 overflow-x-auto px-1 py-1 [scrollbar-width:none]">
      {tabs.map(({ href, label }) => {
        const here = href === "/till" ? pathname === href : pathname.startsWith(href);
        return (
        <Link
          key={href}
          href={href}
          aria-current={here ? "page" : undefined}
          className={cn(
            "focus-visible:ring-ring/60 text-vault-muted hover:text-vault-foreground shrink-0 rounded-full px-4 py-2 text-sm font-medium transition-colors outline-none focus-visible:ring-[3px]",
            here && "bg-gold text-gold-foreground hover:text-gold-foreground",
          )}
        >
          {label}
        </Link>
        );
      })}
    </nav>
  );
}
