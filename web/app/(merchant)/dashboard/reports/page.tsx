import type { Metadata } from "next";
import { ArtIcon } from "@/components/art-icons";
import { WithMerchant } from "@/components/merchant/guard";
import { BusyCard } from "@/components/reports/BusyCard";
import { ClockHint } from "@/components/reports/Clock";
import { Downloads } from "@/components/reports/Downloads";
import { EmailMe } from "@/components/reports/EmailMe";
import { Filters } from "@/components/reports/Filters";
import { KeepCard } from "@/components/reports/KeepCard";
import { ReportNav } from "@/components/reports/ReportNav";
import { SalesPanel } from "@/components/reports/SalesPanel";
import { Shares } from "@/components/reports/Shares";
import { ItemsCard, TimesCard } from "@/components/reports/Tables";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { Soon } from "@/components/shell/Soon";
import { Can } from "@/components/team/Can";
import { Skeleton } from "@/components/ui/skeleton";
import { askedReport, myReportEmails, shopLocations, type Asked } from "@/lib/reports/api";
import { daysIn, rangeText } from "@/lib/reports/days";
import { reportHref } from "@/lib/reports/period";
import { points } from "@/lib/reports/view";
import { placeName } from "@/lib/reports/zones";
import { currentTeam } from "@/lib/team/api";
import { openTill } from "@/lib/till/api";

export const metadata: Metadata = { title: "Reports" };

export default function ReportsPage({ searchParams }: { searchParams: Promise<Asked> }) {
  return (
    <Soon
      fallback={
        <>
          <PageHeader title="Reports" description="What you sold, what it cost and what you keep." />
          <Skeleton className="h-10 w-full max-w-xl rounded-full" />
          <Skeleton className="h-112 rounded-[1.75rem]" />
        </>
      }
    >
      <WithMerchant>{async () => Reports(await searchParams)}</WithMerchant>
    </Soon>
  );
}

// The pictures the shop gave its items. The report stands without them.
async function productPhotos(): Promise<Record<string, string>> {
  const team = await currentTeam();
  const till = await openTill(team.merchantId).catch(() => null);
  return Object.fromEntries((till?.items ?? []).flatMap(({ id, photo }) => (photo ? [[id, photo]] : [])));
}

async function Reports(asked: Asked) {
  const [{ report, period, query }, locations, emails, photos] = await Promise.all([askedReport(asked), shopLocations(), myReportEmails(), productPhotos()]);
  const { times, before } = points(report, new Date());
  // Which hours of the week are busy cannot be told from a day or two.
  const weekly = daysIn(report.from, report.to) >= 7;
  const shares = report.methods.length > 0 && <Shares report={report} locations={locations} />;
  const open = locations.filter((place) => !place.closed || place.id === query.location);
  const file = (what: string) => reportHref({ ...query, compare: undefined }, `/dashboard/reports/csv/${what}`);
  const each = { hour: "hour", day: "day", week: "week", month: "month" }[report.bucket];
  const quiet = report.totals.orders === 0 && report.totals.kept === 0 && !report.before?.totals.orders;

  return (
    <>
      <PageHeader
        title="Reports"
        description={`${rangeText(report.from, report.to, report.today)}, ${placeName(report.time_zone)} time.`}
        actions={
          <>
            <EmailMe emails={emails} />
            <Downloads
              files={[
                { href: file("times"), name: `Sales by ${each}`, note: "One row for each, with a total" },
                { href: file("items"), name: "Items", note: "How many of each, and what they brought in" },
                { href: file("transactions"), name: "Every transaction", note: "Sales, refunds, fees and payouts, one by one" },
              ]}
            />
          </>
        }
      />
      <ReportNav />
      <Filters period={period} query={query} today={report.today} locations={open} currencies={report.currencies} currency={report.currency} />
      <Can permission="account.manage">
        <ClockHint timeZone={report.time_zone} />
      </Can>
      {quiet ? (
        <div className="rise-in flex flex-col items-center px-6 py-14 text-center">
          <ArtIcon name="receipt" className="mb-5 size-40" />
          <h2 className="font-display text-[2.1rem] leading-[0.95]">Nothing sold in these days</h2>
          <p className="text-muted-foreground mt-2 max-w-sm text-pretty">Choose other days, or come back after your next sale. It shows up here right away.</p>
        </div>
      ) : (
        <>
          <SalesPanel report={report} times={times} earlier={before} period={period} />
          <div className="grid grid-cols-1 gap-x-14 gap-y-10 lg:grid-cols-2">
            <KeepCard report={report} />
            {weekly ? <BusyCard week={report.week} currency={report.currency} /> : shares}
          </div>
          <div className={`grid grid-cols-1 items-start gap-x-14 gap-y-10 ${weekly ? "lg:grid-cols-[3fr_2fr]" : ""}`}>
            {report.items.length > 0 && <ItemsCard report={report} photos={photos} />}
            {weekly && shares}
          </div>
          <TimesCard report={report} times={times} />
        </>
      )}
    </>
  );
}
