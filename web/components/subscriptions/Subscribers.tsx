import Link from "next/link";
import { ArrowRight } from "@/components/icons";
import { StatusBadge } from "@/components/StatusBadge";
import { Time } from "@/components/Time";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { restMoney } from "@/lib/merchant/format";
import { dayStyle, nextStep, refusedText, subscriberMark, who, type Subscriber } from "@/lib/merchant/subscriptions";

// Who has it, where they stand and what happens next. plan names the plan where the list holds several.
export function Subscribers({ subscribers, plan = false }: { subscribers: Subscriber[]; plan?: boolean }) {
  return (
    <div className="surface overflow-hidden">
      <Table>
        <TableHeader className="max-md:sr-only">
          <TableRow>
            <TableHead className="pl-6">Customer</TableHead>
            <TableHead>Status</TableHead>
            <TableHead className="max-md:hidden">Next</TableHead>
            <TableHead className="text-right">Price</TableHead>
            <TableHead className="w-10 max-md:hidden">
              <span className="sr-only">Open</span>
            </TableHead>
          </TableRow>
        </TableHeader>
        <TableBody>
          {subscribers.map((sub) => {
            const { status, label } = subscriberMark(sub);
            const next = nextStep(sub);
            return (
              <TableRow key={sub.id} className="group relative">
                <TableCell className="max-w-0 py-3.5 pl-5 whitespace-normal md:w-2/5 md:pl-6 max-md:w-full">
                  <Link
                    href={`/dashboard/subscriptions/people/${sub.id}`}
                    className="focus-visible:after:ring-ring/60 block truncate font-medium outline-none after:absolute after:inset-0 focus-visible:after:rounded-lg focus-visible:after:ring-[3px] focus-visible:after:ring-inset"
                  >
                    {who(sub)}
                  </Link>
                  <span className="text-muted-foreground block truncate text-xs">
                    {sub.status === "past_due" ? refusedText(sub.failure_code) : plan ? sub.plan_name : sub.pay_with === "card" ? "Pays by card" : "Pays from the balance"}
                  </span>
                </TableCell>
                <TableCell>
                  <StatusBadge status={status} label={label} />
                </TableCell>
                <TableCell className="text-muted-foreground text-sm max-md:hidden">
                  {next.label} {next.at && <Time at={next.at} day={dayStyle(sub)} />}
                </TableCell>
                <TableCell className="tabular pr-5 text-right font-semibold md:pr-2">{restMoney(sub.amount, sub.currency)}</TableCell>
                <TableCell className="pr-5 max-md:hidden">
                  <ArrowRight className="text-muted-foreground size-4 transition-transform group-hover:translate-x-0.5 motion-reduce:transition-none" aria-hidden />
                </TableCell>
              </TableRow>
            );
          })}
        </TableBody>
      </Table>
    </div>
  );
}
