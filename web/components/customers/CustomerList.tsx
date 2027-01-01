import Link from "next/link";
import { Coin } from "@/components/brand/Coin";
import { ArrowRight, Mail } from "@/components/icons";
import { Badge } from "@/components/ui/badge";
import { money } from "@/lib/billing/plans";
import { customerName, GROUP_LABEL, seconds, type Customer, type Group } from "@/lib/merchant/customers";
import { plural } from "@/lib/merchant/format";
import { timeAgo } from "@/lib/merchant/orders";

const TONES = { regular: "info", new: "secondary", occasional: "secondary", lapsed: "outline" } as const satisfies Record<Group, string>;

export function GroupBadge({ group }: { group: Group }) {
  return <Badge variant={TONES[group]}>{GROUP_LABEL[group]}</Badge>;
}

// One customer a row; the whole row opens them.
export function CustomerList({ customers, now }: { customers: Customer[]; now: number }) {
  return (
    <ul className="divide-y border-y">
      {customers.map((customer) => (
        <li key={customer.id} className="group hover:bg-accent/40 relative flex items-center gap-4 px-0.5 py-3.5 transition-colors">
          <Coin name={customer.name ?? customer.email ?? customer.code} finish={customer.email ? undefined : "pearl"} />
          <div className="min-w-0 flex-1 md:grid md:grid-cols-[minmax(0,1fr)_8rem_8rem_7rem] md:items-center md:gap-4">
            <div className="min-w-0">
              <Link
                href={`/dashboard/customers/${customer.id}`}
                className="focus-visible:after:ring-ring/60 flex items-center gap-2 font-medium outline-none after:absolute after:inset-0 focus-visible:after:rounded-lg focus-visible:after:ring-[3px] focus-visible:after:ring-inset"
              >
                <span className="truncate">{customerName(customer)}</span>
                {customer.messages && <Mail className="text-muted-foreground size-4 shrink-0" aria-label="Agreed to messages" />}
              </Link>
              <p className="text-muted-foreground mt-0.5 truncate text-xs">
                {customer.name && customer.email && <span className="max-md:hidden">{customer.email} · </span>}
                {plural(customer.visits, "visit")}
                <span className="md:hidden"> · {timeAgo(seconds(customer.last_visit_at), now)}</span>
              </p>
            </div>
            <div className="max-md:hidden">
              <GroupBadge group={customer.group} />
            </div>
            <p className="text-muted-foreground text-sm max-md:hidden">{timeAgo(seconds(customer.last_visit_at), now)}</p>
            <p className="tabular text-right font-semibold max-md:hidden">{money(customer.spent)}</p>
          </div>
          <div className="text-right md:hidden">
            <p className="tabular font-semibold">{money(customer.spent)}</p>
            <p className="text-muted-foreground mt-0.5 text-xs">{GROUP_LABEL[customer.group]}</p>
          </div>
          <ArrowRight className="text-muted-foreground size-4 transition-transform group-hover:translate-x-0.5 max-md:hidden motion-reduce:transition-none" aria-hidden />
        </li>
      ))}
    </ul>
  );
}
