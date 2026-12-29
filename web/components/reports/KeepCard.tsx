import { Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { restMoney } from "@/lib/merchant/format";
import type { SalesReport } from "@/lib/reports/types";
import { statement } from "@/lib/reports/view";
import { cn } from "@/lib/utils";

// From what was sold down to what the shop keeps, one cost at a time. Every line hangs where the one above it ended.
export function KeepCard({ report }: { report: SalesReport }) {
  const { totals, before, currency } = report;
  const money = (amount: number) => restMoney(amount, currency);
  const inside = [
    ["sales tax", totals.tax],
    ["tips", totals.tips],
    ["delivery", totals.shipping],
  ].filter(([, amount]) => amount !== 0);
  return (
    <Card className="min-w-0">
      <CardHeader>
        <CardTitle>What you keep</CardTitle>
        <CardDescription>Your sales, and everything that came off them in these days.</CardDescription>
      </CardHeader>
      <CardContent>
        <table className="w-full text-sm" data-testid="keep">
          <thead className={before ? "text-muted-foreground text-xs max-sm:sr-only big-text:sr-only" : "sr-only"}>
            <tr>
              <th scope="col">
                <span className="sr-only">What</span>
              </th>
              <th scope="col" className="w-28 pb-1 text-right font-normal">
                These days
              </th>
              {before && (
                <th scope="col" className="w-28 pb-1 text-right font-normal max-sm:hidden">
                  Before
                </th>
              )}
            </tr>
          </thead>
          <tbody className="divide-y">
            {statement(totals, before?.totals ?? null).map((line) => (
              <tr key={line.key} className={cn("align-top", line.total && "font-semibold")}>
                <th scope="row" className={cn("py-3 pr-4 text-left", !line.total && "font-normal")}>
                  {line.label}
                  <span className="bg-foreground/6 mt-2 block h-1.5 rounded-full" aria-hidden>
                    <span
                      className={cn("block h-full rounded-full", line.total ? "bg-foreground" : "bg-foreground/40")}
                      style={{ marginLeft: `${line.from * 100}%`, width: `${(line.to - line.from) * 100}%`, minWidth: line.amount === 0 ? 0 : 3 }}
                    />
                  </span>
                </th>
                <td className="tabular w-28 py-3 text-right whitespace-nowrap">{money(line.amount)}</td>
                {before && <td className="tabular text-muted-foreground w-28 py-3 text-right font-normal whitespace-nowrap max-sm:hidden">{money(line.before ?? 0)}</td>}
              </tr>
            ))}
          </tbody>
        </table>
      </CardContent>
      {(inside.length > 0 || totals.payouts > 0) && (
        <CardFooter className="text-muted-foreground mt-auto block space-y-1 border-t pt-5 text-sm">
          {inside.length > 0 && <p>Your sales include {joined(inside.map(([name, amount]) => `${money(amount as number)} of ${name}`))}, after refunds.</p>}
          {totals.payouts > 0 && <p>{money(totals.payouts)} went to your bank.</p>}
        </CardFooter>
      )}
    </Card>
  );
}

const joined = (parts: string[]) => (parts.length < 2 ? parts.join("") : `${parts.slice(0, -1).join(", ")} and ${parts[parts.length - 1]}`);
