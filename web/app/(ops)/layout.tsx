import type { Metadata } from "next";
import { OperatorIdentity, OperatorMenu } from "@/components/ops/OperatorMenu";
import { ConsoleShell } from "@/components/shell/ConsoleShell";
import type { NavItem } from "@/components/shell/ConsoleNav";
import { Soon } from "@/components/shell/Soon";

export const metadata: Metadata = {
  title: { template: "%s · jwallet staff", default: "jwallet staff" },
};

const items: NavItem[] = [
  { href: "/customers", label: "Customers", icon: "customers" },
  { href: "/risk", label: "Fraud", icon: "risk" },
  { href: "/help-desk", label: "Questions", icon: "questions" },
  { href: "/recon", label: "Reconciliation", icon: "recon" },
  { href: "/disputes", label: "Disputes", icon: "disputes" },
  { href: "/ledger", label: "Ledger lookup", short: "Ledger", icon: "ledger" },
  { href: "/incidents", label: "Status page", short: "Status", icon: "incidents" },
  { href: "/features", label: "Features", icon: "features" },
  { href: "/personal-data", label: "Personal data", short: "Data", icon: "personalData" },
  { href: "/audit", label: "Audit log", short: "Audit", icon: "audit" },
];

// Ops console shell. Pages under (ops) only read, except for what goes to core as
// the signed-in operator: stopping and allowing what a customer does, deciding
// about fraud, answering questions, writing on the status page and switching
// features on and off. The rest belongs
// to the service that owns the data (dispute workflow, recon, core). OperatorIdentity
// sends anyone without a live session to sign in, and the ops API refuses
// every query without one, so no page shows data on its own say-so.
export default function OpsLayout({ children }: { children: React.ReactNode }) {
  return (
    <ConsoleShell
      band="Staff"
      items={items}
      search="customers"
      identity={
        <Soon>
          <OperatorIdentity />
        </Soon>
      }
      footer={<OperatorMenu />}
    >
      {children}
    </ConsoleShell>
  );
}
