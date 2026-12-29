import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { restMoney } from "@/lib/merchant/format";
import type { Location } from "@/lib/merchant/locations";
import type { Keyed, SalesReport } from "@/lib/reports/types";
import { CHANNELS, METHODS, NOWHERE, ordersText } from "@/lib/reports/view";

// How people paid and where they bought, each as a ranked list.
export function Shares({ report, locations }: { report: SalesReport; locations: Location[] }) {
  const names = Object.fromEntries(locations.map(({ id, name }) => [id, name]));
  const places = report.locations.length > 1 || report.locations.some(({ key }) => key !== NOWHERE);
  return (
    <Card className="min-w-0">
      <CardHeader>
        <CardTitle>How it was sold</CardTitle>
      </CardHeader>
      <CardContent className="space-y-8">
        <Share title="Paid with" rows={report.methods} names={METHODS} currency={report.currency} />
        <Share title="Sold through" rows={report.channels} names={CHANNELS} currency={report.currency} />
        {places && <Share title="Location" rows={report.locations} names={{ ...names, [NOWHERE]: "Not at a location" }} currency={report.currency} />}
      </CardContent>
    </Card>
  );
}

function Share({ title, rows, names, currency }: { title: string; rows: Keyed[]; names: Record<string, string>; currency: string }) {
  const sold = rows.filter((row) => row.sales > 0);
  const all = sold.reduce((sum, row) => sum + row.sales, 0);
  return (
    <section>
      <h3 className="text-muted-foreground mb-3 text-sm">{title}</h3>
      <ul className="space-y-3.5 text-sm">
        {sold.map((row) => (
          <li key={row.key}>
            <div className="flex items-baseline justify-between gap-3">
              <span className="big-text:whitespace-normal min-w-0 truncate font-medium">{names[row.key] ?? "A closed location"}</span>
              <span className="tabular shrink-0 font-medium">{restMoney(row.sales, currency)}</span>
            </div>
            <div className="bg-foreground/6 mt-2 h-1.5 rounded-full" aria-hidden>
              <div className="bg-foreground h-full rounded-full" style={{ width: `${(row.sales / all) * 100}%`, minWidth: 3 }} />
            </div>
            <div className="text-muted-foreground tabular mt-1.5 flex justify-between gap-3 text-xs">
              <span>{ordersText(row.orders)}</span>
              <span>{share(row.sales / all)}</span>
            </div>
          </li>
        ))}
      </ul>
    </section>
  );
}

const share = (part: number) => (part > 0 && part < 0.01 ? "Under 1%" : `${Math.round(part * 100)}%`);
