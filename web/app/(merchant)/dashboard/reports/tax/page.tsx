import type { Metadata } from "next";
import Link from "next/link";
import { WithMerchant } from "@/components/merchant/guard";
import { Headline, Tally } from "@/components/merchant/Stage";
import { Downloads } from "@/components/reports/Downloads";
import { Filters } from "@/components/reports/Filters";
import { ReportNav } from "@/components/reports/ReportNav";
import { TaxTable } from "@/components/reports/TaxTable";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { Soon } from "@/components/shell/Soon";
import { Skeleton } from "@/components/ui/skeleton";
import { restMoney } from "@/lib/merchant/format";
import { askedReport, type Asked } from "@/lib/reports/api";
import { rangeText } from "@/lib/reports/days";
import { taxDue } from "@/lib/reports/view";
import type { TaxSettings } from "@/lib/tax";
import { currentTeam, teamApi } from "@/lib/team/api";

export const metadata: Metadata = { title: "Sales tax" };

const PATH = "/dashboard/reports/tax";

export default function TaxPage({ searchParams }: { searchParams: Promise<Asked> }) {
  return (
    <Soon fallback={<Skeleton className="h-112 rounded-[1.75rem]" />}>
      <WithMerchant>{async () => TaxSummary(await searchParams)}</WithMerchant>
    </Soon>
  );
}

async function TaxSummary(asked: Asked) {
  const { organisation, merchantId } = await currentTeam();
  const [{ report, period, query }, settings] = await Promise.all([
    askedReport({ period: asked.period, from: asked.from, to: asked.to, currency: asked.currency, compare: "none" }, { usual: "quarter" }),
    teamApi<TaxSettings>(`/app/organisations/${organisation.id}/tax?merchant_id=${merchantId}`),
  ]);
  const due = taxDue(report.taxes);
  const money = (amount: number) => restMoney(amount, report.currency);
  const days = rangeText(report.from, report.to, report.today);
  const file = new URLSearchParams({ period: "custom", from: report.from, to: report.to, currency: report.currency });
  const taxed = report.taxes.some((tax) => tax.name !== "");
  return (
    <>
      <PageHeader
        title="Sales tax"
        description="What you collected for the tax office, for your next return."
        actions={<Downloads files={[{ href: `/dashboard/reports/csv/taxes?${file}`, name: "Tax by rate", note: "Sales, refunds and tax for each rate" }]} />}
      />
      <ReportNav />
      <Filters period={period} query={{ ...query, compare: undefined }} today={report.today} currencies={report.currencies} currency={report.currency} path={PATH} usual="quarter" />
      <Tally aria-label="Tax to pay">
        <Headline
          label={`Tax to pay for ${days}`}
          value={money(due.tax)}
          testId="tax-due"
          note={settings.number ? `Your tax number is ${settings.number}.` : "Put this much aside for your next return."}
        />
        <dl className="grid gap-4">
          <div className="flex items-baseline justify-between gap-4 border-b pb-4">
            <dt className="text-muted-foreground">Taxed sales, before tax</dt>
            <dd className="tabular font-semibold">{money(due.net)}</dd>
          </div>
          <div className="flex items-baseline justify-between gap-4">
            <dt className="text-muted-foreground">Tax taken off for refunds</dt>
            <dd className="tabular font-semibold">{money(due.refunded)}</dd>
          </div>
        </dl>
      </Tally>
      {report.taxes.length > 0 && <TaxTable taxes={report.taxes} currency={report.currency} />}
      <p className="text-muted-foreground max-w-2xl text-sm text-pretty">
        {taxed ? "A refund takes its tax off in the days it was given back. " : "No sale in these days had sales tax. "}
        jwallet adds up the tax but does not pay or file it for you. Rates are set in{" "}
        <Link href="/dashboard/settings#tax" className="text-foreground underline underline-offset-4">
          Settings
        </Link>
        .
      </p>
    </>
  );
}
