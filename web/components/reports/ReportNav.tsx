"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { cn } from "@/lib/utils";

const PAGES = [
  ["/dashboard/reports", "Sales"],
  ["/dashboard/reports/statement", "Statements"],
  ["/dashboard/reports/tax", "Sales tax"],
  ["/dashboard/reports/accounting", "Accounting"],
];

export function ReportNav() {
  const pathname = usePathname();
  return (
    <nav aria-label="Reports" className="-mx-4 flex gap-6 overflow-x-auto border-b px-4 [scrollbar-width:none] md:mx-0 md:px-0 print:hidden">
      {PAGES.map(([href, label]) => {
        const here = pathname === href;
        return (
          <Link
            key={href}
            href={href}
            aria-current={here ? "page" : undefined}
            className={cn(
              "focus-visible:ring-ring/50 text-muted-foreground hover:text-foreground -mb-px shrink-0 rounded-t-md border-b-2 border-transparent py-3 text-sm font-medium transition-colors outline-none focus-visible:ring-[3px]",
              here && "border-foreground text-foreground",
            )}
          >
            {label}
          </Link>
        );
      })}
    </nav>
  );
}
