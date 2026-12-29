import type { Metadata } from "next";
import { Suspense } from "react";
import { OperatorIdentity, OperatorMenu } from "@/components/ops/OperatorMenu";
import { ConsoleShell } from "@/components/shell/ConsoleShell";
import type { NavItem } from "@/components/shell/ConsoleNav";

export const metadata: Metadata = {
  title: { template: "%s · jwallet ops", default: "jwallet ops" },
};

const items: NavItem[] = [
  { href: "/recon", label: "Reconciliation", icon: "recon" },
  { href: "/disputes", label: "Disputes", icon: "disputes" },
  { href: "/ledger", label: "Ledger lookup", short: "Ledger", icon: "ledger" },
  { href: "/audit", label: "Audit log", short: "Audit", icon: "audit" },
];

// Ops console shell. Every page under (ops) is read-only: actions belong to
// the service that owns the data (dispute workflow, recon, core). OperatorIdentity
// sends anyone without a live session to sign in, and the ops API refuses
// every query without one, so no page shows data on its own say-so.
export default function OpsLayout({ children }: { children: React.ReactNode }) {
  return (
    <ConsoleShell
      area="Ops"
      items={items}
      search={{ label: "Look up in the ledger", href: "/ledger?q=" }}
      identity={
        <Suspense>
          <OperatorIdentity />
        </Suspense>
      }
      footer={<OperatorMenu />}
    >
      {children}
    </ConsoleShell>
  );
}
