import Link from "next/link";
import { Time } from "@/components/Time";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import type { PayoutTransaction } from "@/lib/merchant/api";
import { restMoney } from "@/lib/merchant/format";
import { lineHref, lineName } from "@/lib/merchant/payouts";
import { payoutLine } from "@/lib/merchant/words";

// The sales, refunds and disputes in a payout. Wide screens show how the fee came off;
// a phone gets what the line is and what it added, like the other lists (Records).
// A tablet has room for the sums and puts the kind of line under its name.
export function PayoutLines({ lines }: { lines: PayoutTransaction[] }) {
  return (
    <Table className="big-text:block lg:max-xl:[&_td]:px-1 lg:max-xl:[&_th]:px-1">
      <TableHeader className="max-md:sr-only">
        <TableRow>
          <TableHead>What</TableHead>
          <TableHead className="max-xl:hidden">Type</TableHead>
          <TableHead className="max-md:hidden">Date</TableHead>
          <TableHead className="text-right max-md:hidden">Amount</TableHead>
          <TableHead className="text-right max-md:hidden">Fee</TableHead>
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
              <TableCell className="py-3.5 max-md:w-full max-md:max-w-0 big-text:block big-text:max-w-none big-text:pb-0">
                {href ? (
                  <Link
                    href={href}
                    prefetch={false}
                    className="focus-visible:after:ring-ring/60 block truncate font-medium outline-none after:absolute after:inset-0 focus-visible:after:rounded-lg focus-visible:after:ring-[3px] focus-visible:after:ring-inset md:max-w-72 big-text:whitespace-normal"
                  >
                    {name}
                  </Link>
                ) : (
                  <span className="block truncate font-medium md:max-w-72 big-text:whitespace-normal">{name}</span>
                )}
                <span className="text-muted-foreground mt-1 block truncate text-xs md:hidden big-text:whitespace-normal">
                  {name === type ? null : `${type}, `}
                  <Time at={line.created} />
                </span>
                {name !== type && <span className="text-muted-foreground hidden text-xs md:max-xl:block">{type}</span>}
              </TableCell>
              <TableCell className="text-muted-foreground max-xl:hidden">{name === type ? null : type}</TableCell>
              <TableCell className="text-muted-foreground max-md:hidden">
                <Time at={line.created} />
              </TableCell>
              <TableCell className="tabular text-right max-md:hidden">{restMoney(line.amount, line.currency)}</TableCell>
              <TableCell className="text-muted-foreground tabular text-right max-md:hidden">{Number(line.fee) === 0 ? null : restMoney((-BigInt(line.fee)).toString(), line.currency)}</TableCell>
              <TableCell className="tabular py-3.5 text-right font-semibold big-text:block big-text:pt-1 big-text:pl-0.5 big-text:text-left">{restMoney(line.net, line.currency)}</TableCell>
            </TableRow>
          );
        })}
      </TableBody>
    </Table>
  );
}
