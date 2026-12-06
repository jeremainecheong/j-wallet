"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { BookOpen, Gavel, Landmark, LayoutDashboard, Scale, Webhook, type LucideIcon } from "lucide-react";
import { cn } from "@/lib/utils";

// Icons by name so server layouts can pass plain data.
const ICONS = { dashboard: LayoutDashboard, payouts: Landmark, webhooks: Webhook, recon: Scale, disputes: Gavel, ledger: BookOpen } satisfies Record<
  string,
  LucideIcon
>;

export type NavItem = { href: string; label: string; icon: keyof typeof ICONS; exact?: boolean };

export function ConsoleNavLinks({ items, pathname }: { items: NavItem[]; pathname: string | null }) {
  return (
    <nav className="flex gap-1 overflow-x-auto px-3 pb-3 md:flex-col md:pb-0" aria-label="Sections">
      {items.map((item) => {
        const Icon = ICONS[item.icon];
        const active =
          !!pathname && (item.exact ? pathname === item.href : pathname === item.href || pathname.startsWith(`${item.href}/`));
        return (
          <Link
            key={item.href}
            href={item.href}
            aria-current={active ? "page" : undefined}
            className={cn(
              "text-sidebar-foreground/80 hover:bg-sidebar-accent hover:text-sidebar-accent-foreground flex items-center gap-2 rounded-md px-3 py-2 text-sm font-medium whitespace-nowrap transition-colors",
              active && "bg-sidebar-accent text-sidebar-accent-foreground",
            )}
          >
            <Icon className="size-4" aria-hidden />
            {item.label}
          </Link>
        );
      })}
    </nav>
  );
}

export function ConsoleNav({ items }: { items: NavItem[] }) {
  return <ConsoleNavLinks items={items} pathname={usePathname()} />;
}
