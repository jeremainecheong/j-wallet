import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { WithMerchant } from "@/components/merchant/guard";
import { Downloads } from "@/components/reports/Downloads";
import { Filters } from "@/components/reports/Filters";
import { ReportNav } from "@/components/reports/ReportNav";
import { TaxTable } from "@/components/reports/TaxTable";
import { PageHeader } from "@/components/shell/ConsoleShell";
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
    <Suspense fallback={<Skeleton className="h-112 rounded-[2rem]" />}>
      <WithMerchant>{async () => TaxSummary(await searchParams)}</WithMerchant>
    </Suspense>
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
      <section aria-label="Tax to pay" className="bg-vault ring-foil rise-in relative isolate overflow-hidden rounded-[2rem] p-6 md:p-8">
        <h2 className="text-vault-muted text-sm">Tax to pay for {days}</h2>
        <p data-testid="tax-due" className="tabular mt-2 big-text:text-[1.7rem] text-[2.6rem] leading-none font-semibold tracking-tight md:text-[3.4rem]">
          {money(due.tax)}
        </p>
        <p className="text-vault-muted mt-3 text-sm">
          On {money(due.net)} of taxed sales before tax{due.refunded !== 0 && <>, with {money(due.refunded)} of tax already taken off for refunds</>}.{settings.number && <> Your tax number is {settings.number}.</>}
        </p>
      </section>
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
