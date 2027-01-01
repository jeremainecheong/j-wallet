import Link from "next/link";
import { Time } from "@/components/Time";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import type { PayoutTransaction } from "@/lib/merchant/api";
import { restMoney } from "@/lib/merchant/format";
import { lineHref, lineName } from "@/lib/merchant/payouts";
import { payoutLine } from "@/lib/merchant/words";

// The sales, refunds and disputes in a payout. Where there is room it shows how the fee came off;
// a phone and a tablet get what the line is and what it added, like the other lists (Records).
// In between, the kind of line goes under its name.
export function PayoutLines({ lines }: { lines: PayoutTransaction[] }) {
  return (
    <Table className="big-text:block">
      <TableHeader className="@max-3xl:sr-only">
        <TableRow>
          <TableHead>What</TableHead>
          <TableHead className="@max-4xl:hidden">Type</TableHead>
          <TableHead className="@max-3xl:hidden">Date</TableHead>
          <TableHead className="text-right @max-3xl:hidden">Amount</TableHead>
          <TableHead className="text-right @max-3xl:hidden">Fee</TableHead>
          <TableHead className="text-right">In this payout</TableHead>
        </TableRow>
      </TableHeader>
      <TableBody className="big-text:block">
        {lines.map((line) => {
          const href = lineHref(line);
          const name = lineName(line);
          const type = payoutLine(line.type);
          return (
            <TableRow key={line.id} className="relative big-text:block">
              <TableCell className="py-3.5 @max-3xl:w-full @max-3xl:max-w-0 big-text:block big-text:max-w-none big-text:pb-0">
                {href ? (
                  <Link
                    href={href}
                    prefetch={false}
                    className="focus-visible:after:ring-ring/60 block truncate font-medium outline-none after:absolute after:inset-0 focus-visible:after:rounded-lg focus-visible:after:ring-[3px] focus-visible:after:ring-inset @3xl:max-w-72 big-text:whitespace-normal"
                  >
                    {name}
                  </Link>
                ) : (
                  <span className="block truncate font-medium @3xl:max-w-72 big-text:whitespace-normal">{name}</span>
                )}
                <span className="text-muted-foreground mt-1 block text-xs text-pretty whitespace-normal @3xl:hidden">
                  {name === type ? null : `${type}, `}
                  <Time at={line.created} />
                </span>
                {name !== type && <span className="text-muted-foreground hidden text-xs @3xl:@max-4xl:block">{type}</span>}
              </TableCell>
              <TableCell className="text-muted-foreground @max-4xl:hidden">{name === type ? null : type}</TableCell>
              <TableCell className="text-muted-foreground @max-3xl:hidden">
                <Time at={line.created} />
              </TableCell>
              <TableCell className="tabular text-right @max-3xl:hidden">{restMoney(line.amount, line.currency)}</TableCell>
              <TableCell className="text-muted-foreground tabular text-right @max-3xl:hidden">{Number(line.fee) === 0 ? null : restMoney((-BigInt(line.fee)).toString(), line.currency)}</TableCell>
              <TableCell className="tabular py-3.5 text-right font-semibold big-text:block big-text:pt-1 big-text:pl-0.5 big-text:text-left">{restMoney(line.net, line.currency)}</TableCell>
            </TableRow>
          );
        })}
      </TableBody>
    </Table>
  );
}
