import type { Metadata } from "next";
import { Eye } from "@/components/icons";
import { ConsoleShell } from "@/components/shell/ConsoleShell";
import type { NavItem } from "@/components/shell/ConsoleNav";

export const metadata: Metadata = {
  title: { template: "%s · jwallet ops", default: "jwallet ops" },
};

const items: NavItem[] = [
  { href: "/recon", label: "Reconciliation", icon: "recon" },
  { href: "/disputes", label: "Disputes", icon: "disputes" },
  { href: "/ledger", label: "Ledger lookup", icon: "ledger" },
];

// Ops console shell. Every page under (ops) is read-only: actions belong to
// the service that owns the data (dispute workflow, recon, core).
export default function OpsLayout({ children }: { children: React.ReactNode }) {
  return (
    <ConsoleShell
      area="Ops"
      items={items}
      footer={
        <span className="text-sidebar-foreground/70 inline-flex items-center gap-1 text-xs" title="Read-only">
          <Eye className="size-3.5" /> Read-only
        </span>
      }
    >
      {children}
    </ConsoleShell>
  );
}
