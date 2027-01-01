import type { Metadata } from "next";
import { WithMerchant } from "@/components/merchant/guard";
import { Downloads } from "@/components/reports/Downloads";
import { MonthPicker } from "@/components/reports/MonthPicker";
import { ReportNav } from "@/components/reports/ReportNav";
import { StatementSheet } from "@/components/reports/StatementSheet";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { Soon } from "@/components/shell/Soon";
import { PrintButton } from "@/components/till/PrintButton";
import { Skeleton } from "@/components/ui/skeleton";
import { askedStatement, type Asked } from "@/lib/reports/api";
import { dayText } from "@/lib/reports/days";
import { placeName } from "@/lib/reports/zones";
import { currentTeam } from "@/lib/team/api";

export const metadata: Metadata = { title: "Statement" };

const PATH = "/dashboard/reports/statement";

export default function StatementPage({ searchParams }: { searchParams: Promise<Asked> }) {
  return (
    <Soon fallback={<Skeleton className="h-160 rounded-[2rem]" />}>
      <WithMerchant>{async () => MonthStatement(await searchParams)}</WithMerchant>
    </Soon>
  );
}

async function MonthStatement(asked: Asked) {
  const [{ statement, month, today }, { organisation }] = await Promise.all([askedStatement(asked), currentTeam()]);
  const name = dayText(month.from, { month: "long" });
  const query = new URLSearchParams({ month: month.id, currency: statement.currency });
  return (
    <>
      <div className="print:hidden">
        <PageHeader
          title="Statements"
          description={month.over ? "What came in, what went out and what was left, month by month." : `${name} is not over yet. This is where it stands.`}
          actions={
            <>
              <PrintButton />
              <Downloads
                files={[
                  { href: `/dashboard/reports/csv/statement?${query}`, name: "This statement", note: "The same lines, as a spreadsheet" },
                  { href: `/dashboard/reports/csv/transactions?${new URLSearchParams({ period: "custom", from: month.from, to: month.to, currency: statement.currency })}`, name: `Every transaction in ${name}`, note: "Sales, refunds, fees and payouts, one by one" },
                ]}
              />
            </>
          }
        />
      </div>
      <ReportNav />
      <MonthPicker month={month} today={today} path={PATH} query={statement.currencies.length > 1 ? { currency: statement.currency } : {}} />
      <StatementSheet statement={statement} shop={organisation.name} address={`${statement.currency.toUpperCase()}, ${placeName(statement.time_zone)} time`} />
    </>
  );
}
