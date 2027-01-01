import Link from "next/link";
import { ArrowRight } from "@/components/icons";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { cn } from "@/lib/utils";

export type RecordRow = {
  id: string;
  // Left out where there is nothing more to open.
  href?: string;
  name: React.ReactNode;
  // Second line under the name. Two lines a row have room for it only in place of the time.
  note?: string;
  phoneNote?: string;
  status: React.ReactNode;
  when: React.ReactNode;
  amount: string;
  // It came in while this list was on the screen.
  fresh?: boolean;
};

// A list of orders, payouts or disputes. Where there is room, a column for each
// fact; on a phone or beside something else two lines a row, so the amount is
// never off the edge. dense: staff read a lot of them, so a row is one line,
// 44 pixels high. sentences: the names say why something happened, so the two
// lines show them whole.
export function Records({ what, rows, whenLabel = "Created", dense = false, sentences = false }: { what: string; rows: RecordRow[]; whenLabel?: string; dense?: boolean; sentences?: boolean }) {
  const oneLine = sentences ? "@max-3xl:text-pretty @max-3xl:whitespace-normal @3xl:truncate" : "truncate";
  return (
    <Table className="big-text:block">
      <TableHeader className="@max-3xl:sr-only">
        <TableRow>
          <TableHead>{what}</TableHead>
          <TableHead className="@max-3xl:hidden">Status</TableHead>
          <TableHead className="@max-3xl:hidden">{whenLabel}</TableHead>
          <TableHead className="text-right">Amount</TableHead>
          <TableHead className="w-10 @max-3xl:hidden">
            <span className="sr-only">Open</span>
          </TableHead>
        </TableRow>
      </TableHeader>
      <TableBody className="big-text:block">
        {rows.map((row) => (
          // The link covers the whole row, so the row is one big target with one name.
          <TableRow key={row.id} className={cn("group relative h-14 big-text:block big-text:h-auto", dense && "xl:h-11", row.fresh && "arrives")}>
            <TableCell className={cn("py-3.5 @max-3xl:w-full @max-3xl:max-w-0 big-text:block big-text:max-w-none big-text:pb-0", dense && "xl:py-2")}>
              <div className={dense ? "xl:flex xl:items-baseline xl:gap-3" : undefined}>
              {row.href ? (
                <Link
                  href={row.href}
                  className={cn(
                    "focus-visible:after:ring-ring/60 block font-medium outline-none after:absolute after:inset-0 focus-visible:after:rounded-lg focus-visible:after:ring-[3px] focus-visible:after:ring-inset @3xl:max-w-72 big-text:whitespace-normal",
                    oneLine,
                  )}
                >
                  {row.name}
                </Link>
              ) : (
                <span className={cn("block font-medium @3xl:max-w-72 big-text:whitespace-normal", oneLine)}>{row.name}</span>
              )}
              <span className="text-muted-foreground mt-1 block text-xs text-pretty whitespace-normal @3xl:hidden">{row.phoneNote ?? row.when}</span>
              {row.note && <span className={cn("text-muted-foreground hidden text-xs @3xl:block @3xl:max-xl:whitespace-normal", dense && "xl:text-sm")}>{row.note}</span>}
              </div>
            </TableCell>
            <TableCell className={cn("@max-3xl:hidden", dense && "xl:py-2")}>{row.status}</TableCell>
            <TableCell className="text-muted-foreground @max-3xl:hidden">{row.when}</TableCell>
            <TableCell className="py-3 text-right @max-3xl:py-3.5 @max-3xl:pr-0.5 big-text:block big-text:pt-1 big-text:pl-0.5 big-text:text-left">
              <span className="tabular font-semibold">{row.amount}</span>
              <span className="mt-1 flex justify-end @3xl:hidden big-text:justify-start">{row.status}</span>
            </TableCell>
            <TableCell className="@max-3xl:hidden">
              {row.href && (
                <ArrowRight
                  className="text-muted-foreground size-4 transition-transform group-hover:translate-x-0.5 motion-reduce:transition-none"
                  aria-hidden
                />
              )}
            </TableCell>
          </TableRow>
        ))}
      </TableBody>
    </Table>
  );
}
