import type { Metadata } from "next";
import { Suspense } from "react";
import { AppRuntime } from "@/components/app/AppRuntime";
import { ConsoleShell } from "@/components/shell/ConsoleShell";
import type { NavItem } from "@/components/shell/ConsoleNav";
import { StatusNotice } from "@/components/status/Notice";
import { TeamMenu } from "@/components/team/TeamMenu";
import { Skeleton } from "@/components/ui/skeleton";

export const metadata: Metadata = {
  title: { template: "%s · jwallet merchant", default: "Merchant dashboard" },
  // On a home screen the shop is its own app, beside the wallet.
  manifest: "/shop.webmanifest",
  appleWebApp: { capable: true, title: "jwallet shop", statusBarStyle: "default" },
};

const items: NavItem[] = [
  { href: "/dashboard", label: "Orders", icon: "dashboard", exact: true },
  { href: "/dashboard/reports", label: "Reports", icon: "reports" },
  { href: "/dashboard/customers", label: "Customers", icon: "customers" },
  { href: "/till", label: "Till", icon: "till", group: "Sell" },
  { href: "/dashboard/store", label: "Online store", short: "Store", icon: "store" },
  { href: "/dashboard/links", label: "Payment links", short: "Links", icon: "links" },
  { href: "/dashboard/invoices", label: "Invoices", icon: "invoices" },
  { href: "/dashboard/subscriptions", label: "Subscriptions", short: "Members", icon: "subscriptions" },
  { href: "/dashboard/website", label: "Website", icon: "website" },
  { href: "/dashboard/rewards", label: "Rewards", icon: "rewards", group: "Bring them back" },
  { href: "/dashboard/deals", label: "Deals", icon: "deals" },
  { href: "/dashboard/gift-cards", label: "Gift cards", short: "Gifts", icon: "gifts" },
  { href: "/dashboard/discounts", label: "Discounts", icon: "discounts" },
  { href: "/dashboard/payouts", label: "Balance & payouts", short: "Payouts", icon: "payouts", group: "Money" },
  { href: "/dashboard/disputes", label: "Disputes", icon: "disputes" },
  { href: "/dashboard/protection", label: "Protection", icon: "protection" },
  { href: "/dashboard/billing", label: "Billing", icon: "billing" },
  { href: "/dashboard/locations", label: "Locations", icon: "locations", group: "Your shop" },
  { href: "/dashboard/staff", label: "Till staff", short: "Staff", icon: "staff" },
  { href: "/dashboard/team", label: "Team", icon: "team" },
  { href: "/dashboard/settings", label: "Settings", icon: "settings" },
  { href: "/dashboard/webhooks", label: "Webhooks", icon: "webhooks" },
  { href: "/dashboard/api-keys", label: "API keys", short: "Keys", icon: "keys" },
];

export default function MerchantLayout({ children }: { children: React.ReactNode }) {
  return (
    <ConsoleShell
      area="Merchant"
      navy
      items={items}
      identity={
        <div className="-mx-2">
          <Suspense fallback={<Skeleton className="h-13 rounded-2xl bg-foreground/8" />}>
            <TeamMenu />
          </Suspense>
        </div>
      }
      search={{ label: "Find an order", href: "/dashboard?q=" }}
      footer={
        <div className="md:hidden">
          <Suspense fallback={<Skeleton className="size-8 rounded-full bg-foreground/8" />}>
            <TeamMenu compact />
          </Suspense>
        </div>
      }
    >
      <AppRuntime className="top-0" />
      <Suspense>
        <StatusNotice />
      </Suspense>
      {children}
    </ConsoleShell>
  );
}
