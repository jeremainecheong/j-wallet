"use client";

// The wallet month by month, each to keep as a PDF or a spreadsheet. The files are made here, on the person's own device.
import { Download, Loader2, RefreshCw } from "@/components/icons";
import { useCallback, useEffect, useState } from "react";
import { toast } from "sonner";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import { FIND_ACTIVITY_QUERY, STATEMENTS_QUERY, type FindActivityData, type FindActivityVariables, type StatementMonth, type StatementsData, type StatementsVariables } from "@/graphql/statements";
import type { ActivityEntry } from "@/graphql/wallet";
import { graphql } from "@/lib/graphql";
import { formatMoney } from "@/lib/money";
import { monthTitle } from "@/lib/spending";
import { ViewHeader } from "./parts";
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

  if (!loaded) {
    if (!failed) return <Skeleton className="h-96 rounded-3xl" />;
    return (
      <div className="surface flex flex-col items-center gap-4 px-6 py-10 text-center" role="alert">
        <p className="text-muted-foreground text-sm">Your statements did not load.</p>
        <Button variant="outline" onClick={() => setAgain((n) => n + 1)}>
          <RefreshCw /> Try again
        </Button>
      </div>
    );
  }
  return (
    <div className="space-y-6">
      <ViewHeader title="Statements" note="Every line of a month, and what you had before and after." />
      <ul className="grid grid-cols-1 gap-3" data-testid="statements">
        {loaded.months.map(({ month, closing, moneyIn, moneyOut }, i) => (
          <li key={month} className="surface rise-in p-5" style={{ "--i": Math.min(i, 5) } as React.CSSProperties}>
            <div className="flex items-baseline justify-between gap-3 big-text:flex-col">
              <h2 className="font-medium">{monthTitle(month)}</h2>
              <p className="tabular font-semibold">
                <span className="sr-only">{i === 0 ? "Balance now " : "Balance at the end "}</span>
                {formatMoney(closing)}
              </p>
            </div>
            <p className="text-muted-foreground tabular mt-0.5 text-sm">
              {i === 0 ? "So far: " : ""}
              {formatMoney(moneyIn)} in, {formatMoney(moneyOut)} out
            </p>
            <div className="mt-4 flex gap-2">
              {(["pdf", "csv"] as const).map((kind) => (
                <Button key={kind} variant="outline" size="sm" disabled={busy !== null} onClick={() => void download(month, kind)}>
                  {busy === `${month}.${kind}` ? <Loader2 className="animate-spin" /> : <Download />}
                  {kind === "pdf" ? "PDF" : "Spreadsheet"}
                  <span className="sr-only"> for {monthTitle(month)}</span>
                </Button>
              ))}
            </div>
          </li>
        ))}
      </ul>
    </div>
  );
}
