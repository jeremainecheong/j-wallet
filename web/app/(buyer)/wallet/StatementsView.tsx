"use client";

// The wallet month by month, each to keep as a PDF or a spreadsheet. The files are made here, on the person's own device.
import { StatementSheets } from "@/components/buyer/StatementSheets";
import { Download, Loader2 } from "@/components/icons";
import { useCallback, useEffect, useState } from "react";
import { toast } from "sonner";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import { FIND_ACTIVITY_QUERY, STATEMENTS_QUERY, type FindActivityData, type FindActivityVariables, type StatementMonth, type StatementsData, type StatementsVariables } from "@/graphql/statements";
import type { ActivityEntry } from "@/graphql/wallet";
import { graphql } from "@/lib/graphql";
import { formatMoney } from "@/lib/money";
import { monthName, monthTitle } from "@/lib/spending";
import { DidNotLoad, Nothing, Section, Tab, ViewHeader } from "./parts";
import { timeZone } from "./WhenField";

type Kind = "pdf" | "csv";
type Loaded = { email: string | null; walletId: string; months: StatementMonth[] };

const months = async (currency: string, signal?: AbortSignal): Promise<Loaded> => {
  const { viewer } = await graphql<StatementsData, StatementsVariables>(STATEMENTS_QUERY, { currency, timeZone: timeZone() }, { signal });
  if (!viewer) throw new Error("signed out");
  return { email: viewer.email, walletId: viewer.wallet.id, months: viewer.wallet.statements };
};

async function entriesOf({ startsAt, endsAt }: StatementMonth, currency: string): Promise<ActivityEntry[]> {
  const entries: ActivityEntry[] = [];
  let after: string | null = null;
  do {
    const { viewer }: FindActivityData = await graphql<FindActivityData, FindActivityVariables>(FIND_ACTIVITY_QUERY, { currency, first: 100, after, from: startsAt, before: endsAt });
    if (!viewer) throw new Error("signed out");
    entries.push(...viewer.wallet.activity.entries);
    after = viewer.wallet.activity.nextCursor;
  } while (after);
  return entries;
}

// The figures and the lines are two answers. A payment between them makes them differ, so then both are asked for again.
async function statement(name: string, kind: Kind, currency: string): Promise<File> {
  const files = await import("@/lib/statements");
  for (let tries = 0; tries < 3; tries++) {
    const { email, walletId, months: all } = await months(currency);
    const month = all.find((one) => one.month === name);
    if (!month) break;
    const rows = files.statementRows(month, await entriesOf(month, currency));
    if (!files.addsUp(month, rows)) continue;
    const file = `jwallet-${name}.${kind}`;
    return kind === "csv"
      ? new File([files.statementCsv(rows)], file, { type: "text/csv" })
      : new File([files.statementPdf(month, rows, { email, walletId }, new Date())], file, { type: "application/pdf" });
  }
  throw new Error("the statement did not add up");
}

function save(file: File) {
  const link = document.createElement("a");
  link.href = URL.createObjectURL(file);
  link.download = file.name;
  link.click();
  setTimeout(() => URL.revokeObjectURL(link.href), 60_000);
}

export function StatementsView({ currency, version }: { currency: string; version: number }) {
  const [loaded, setLoaded] = useState<Loaded | null>(null);
  const [failed, setFailed] = useState(false);
  const [again, setAgain] = useState(0);
  const [busy, setBusy] = useState<string | null>(null);

  useEffect(() => {
    const controller = new AbortController();
    months(currency, controller.signal)
      .then((answer) => {
        setLoaded(answer);
        setFailed(false);
      })
      .catch(() => !controller.signal.aborted && setFailed(true));
    return () => controller.abort();
  }, [currency, version, again]);

  const download = useCallback(
    async (month: string, kind: Kind) => {
      setBusy(`${month}.${kind}`);
      try {
        save(await statement(month, kind, currency));
      } catch {
        toast.error("Could not make that statement. Try again.");
      } finally {
        setBusy(null);
      }
    },
    [currency],
  );

  if (!loaded) return failed ? <DidNotLoad what="Your statements" onRetry={() => setAgain((n) => n + 1)} /> : <Skeleton className="h-96 rounded-[1.25rem]" />;
  const years = [...new Set(loaded.months.map(({ month }) => month.slice(0, 4)))];
  return (
    <Tab
      side={
        <>
          <ViewHeader title="Statements" note="Every line of a month, and what you had before and after." />
          {loaded.months.length > 0 && <StatementSheets months={loaded.months} className="mt-14 ml-4 -rotate-2 max-lg:hidden" />}
        </>
      }
    >
      {loaded.months.length === 0 ? (
        <Nothing art="receipt" title="No statements yet">
          Your first one begins with your first payment.
        </Nothing>
      ) : (
        <div className="space-y-11" data-testid="statements">
          {years.map((year) => (
            <Section key={year} title={year}>
              <ul className="surface divide-y">
                {loaded.months
                  .filter(({ month }) => month.startsWith(year))
                  .map(({ month, closing, moneyIn, moneyOut }) => {
                    const now = month === loaded.months[0].month;
                    return (
                      <li key={month} className="rise-in flex flex-wrap items-center justify-between gap-x-6 gap-y-2 py-4">
                        <div className="min-w-0 flex-1 basis-64">
                          <div className="flex items-baseline justify-between gap-3 text-[1.15rem] font-semibold tracking-tight big-text:flex-col">
                            <h3>
                              {monthName(month)} <span className="sr-only">{year}</span>
                            </h3>
                            <p className="tabular">
                              <span className="sr-only">{now ? "Balance now " : "Balance at the end "}</span>
                              {formatMoney(closing)}
                            </p>
                          </div>
                          <p className="text-muted-foreground tabular mt-0.5 text-sm">
                            {now ? "So far: " : ""}
                            {formatMoney(moneyIn)} in, {formatMoney(moneyOut)} out
                          </p>
                        </div>
                        <div className="flex gap-1.5">
                          {(["pdf", "csv"] as const).map((kind) => (
                            <Button key={kind} variant="outline" size="sm" disabled={busy !== null} onClick={() => void download(month, kind)}>
                              {busy === `${month}.${kind}` ? <Loader2 className="animate-spin" /> : <Download />}
                              {kind === "pdf" ? "PDF" : "Spreadsheet"}
                              <span className="sr-only"> for {monthTitle(month)}</span>
                            </Button>
                          ))}
                        </div>
                      </li>
                    );
                  })}
              </ul>
            </Section>
          ))}
        </div>
      )}
    </Tab>
  );
}
