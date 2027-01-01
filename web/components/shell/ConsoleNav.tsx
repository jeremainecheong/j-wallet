"use client";

import { Fragment } from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { Activity, Award, BookOpen, Browser, Contacts, Gavel, Gift, IdBadge, Invoice, Key, Landmark, LayoutDashboard, Mail, MapPin, QrCode, Receipt, Repeat, Scale, ShieldAlert, ShieldCheck, Settings, ShoppingCart, Store, Switches, Tag, TrendingUp, Users, UserRound, Wallet, Webhook, type Icon } from "@/components/icons";
import { cn } from "@/lib/utils";

// Icons by name so server layouts can pass plain data.
const ICONS = { dashboard: LayoutDashboard, links: QrCode, reports: TrendingUp, subscriptions: Repeat, website: Browser, invoices: Invoice, till: Store, store: ShoppingCart, payouts: Landmark, webhooks: Webhook, recon: Scale, disputes: Gavel, ledger: BookOpen, audit: ShieldCheck, risk: ShieldAlert, protection: ShieldCheck, keys: Key, team: Users, customers: Contacts, billing: Receipt, settings: Settings, rewards: Award, discounts: Tag, locations: MapPin, staff: IdBadge, incidents: Activity, features: Switches, questions: Mail, personalData: UserRound, deals: Wallet, gifts: Gift } satisfies Record<
  string,
  Icon
>;

// short is the label in the phone's top strip, where four items share 390 px.
export type NavItem = { href: string; label: string; short?: string; icon: keyof typeof ICONS; exact?: boolean; /** Starts a group of this name in the sidebar. */ group?: string };

// The phone's strip is wider than the screen, and the sidebar can be taller: move them so the open section shows. A count
// that arrives later beside another name pushes it aside, so it is shown again, until somebody moves the strip by hand.
export function showInStrip(link: HTMLAnchorElement | null) {
  const strip = link?.parentElement;
  if (!link || !strip) return;
  const show = () => {
    strip.scrollLeft = link.offsetLeft - strip.offsetLeft - (strip.clientWidth - link.clientWidth) / 2;
    const below = link.offsetTop - strip.offsetTop + link.clientHeight + 16 - strip.clientHeight;
    if (below > strip.scrollTop) strip.scrollTop = below;
  };
  show();
  const grown = new ResizeObserver(show);
  for (const one of strip.children) grown.observe(one);
  const stop = () => grown.disconnect();
  strip.addEventListener("pointerdown", stop, { once: true });
  strip.addEventListener("wheel", stop, { once: true, passive: true });
  return stop;
}

export function ConsoleNavLinks({ items, pathname }: { items: NavItem[]; pathname: string | null }) {
  return (
    <nav className="glides flex gap-1 overflow-x-auto px-3 pb-3 lg:min-h-0 lg:flex-1 lg:flex-col lg:gap-px lg:overflow-y-auto lg:px-3 lg:pt-4 lg:pb-4 lg:[scrollbar-width:thin]" aria-label="Sections">
      {items.map((item) => {
        const Icon = ICONS[item.icon];
        const active =
          !!pathname && (item.exact ? pathname === item.href : pathname === item.href || pathname.startsWith(`${item.href}/`));
        return (
          <Fragment key={item.href}>
          {item.group && <p className="text-sidebar-foreground/70 hidden px-3.5 pt-4 pb-1 text-xs lg:block">{item.group}</p>}
          <Link
            href={item.href}
            ref={active ? showInStrip : undefined}
            aria-current={active ? "page" : undefined}
            className={cn(
              "text-sidebar-foreground/80 hover:bg-sidebar-accent hover:text-sidebar-accent-foreground relative flex items-center gap-2.5 rounded-full px-3.5 py-2 text-sm font-medium whitespace-nowrap transition-colors lg:rounded-[10px] lg:py-1.5",
              active &&
                "bg-sidebar-accent text-sidebar-accent-foreground font-semibold",
            )}
          >
            <Icon className="hidden size-4 lg:block" aria-hidden />
            <span className="lg:hidden">{item.short ?? item.label}</span>
            <span className="hidden lg:inline">{item.label}</span>
          </Link>
          </Fragment>
        );
      })}
    </nav>
  );
}

export function ConsoleNav({ items }: { items: NavItem[] }) {
  return <ConsoleNavLinks items={items} pathname={usePathname()} />;
}
