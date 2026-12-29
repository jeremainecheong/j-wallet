import type { Metadata } from "next";
import { LogOut } from "@/components/icons";
import { ConsoleShell } from "@/components/shell/ConsoleShell";
import type { NavItem } from "@/components/shell/ConsoleNav";
import { Button } from "@/components/ui/button";
import { signOut } from "./actions";

export const metadata: Metadata = { title: { template: "%s · jwallet merchant", default: "Merchant dashboard" } };

const items: NavItem[] = [
  { href: "/dashboard", label: "Orders", icon: "dashboard", exact: true },
  { href: "/dashboard/payouts", label: "Balance & payouts", short: "Payouts", icon: "payouts" },
  { href: "/dashboard/disputes", label: "Disputes", icon: "disputes" },
  { href: "/dashboard/webhooks", label: "Webhooks", icon: "webhooks" },
];

export default function MerchantLayout({ children }: { children: React.ReactNode }) {
  return (
    <ConsoleShell
      area="Merchant"
      items={items}
      search={{ label: "Find an order", href: "/dashboard?q=" }}
      footer={
        <form action={signOut}>
          <Button type="submit" variant="ghost" size="icon" aria-label="Sign out" title="Sign out">
            <LogOut />
          </Button>
        </form>
      }
    >
      {children}
    </ConsoleShell>
  );
}
