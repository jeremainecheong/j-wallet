import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { Download } from "@/components/icons";
import { WithMerchant } from "@/components/merchant/guard";
import { Tally } from "@/components/merchant/Stage";
import { BooksForm, Programs } from "@/components/reports/BooksForm";
import { MonthPicker } from "@/components/reports/MonthPicker";
import { ReportNav } from "@/components/reports/ReportNav";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { Button } from "@/components/ui/button";
import { Card, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { restMoney } from "@/lib/merchant/format";
import { askedJournal, type Asked } from "@/lib/reports/api";
import { ACCOUNTS, files, lineLabel, missing, PROGRAMS } from "@/lib/reports/books";
import { dayText, rangeText } from "@/lib/reports/days";
import type { Journal, JournalLine, Program } from "@/lib/reports/types";
import { currentTeam } from "@/lib/team/api";
import { can } from "@/lib/team/team";
import { cn } from "@/lib/utils";

export const metadata: Metadata = { title: "Accounting" };

const PATH = "/dashboard/reports/accounting";

export default function AccountingPage({ searchParams }: { searchParams: Promise<Asked> }) {
  return (
    <Suspense fallback={<Skeleton className="h-160 rounded-[1.75rem]" />}>
      <WithMerchant>{async () => Accounting(await searchParams)}</WithMerchant>
    </Suspense>
  );
}

async function Accounting(asked: Asked) {
  const [{ journal, books, month, by, today }, team] = await Promise.all([askedJournal(asked), currentTeam()]);
  const name = dayText(month.from, { month: "long" });
  const program = PROGRAMS[books.program];
  const query = { program: books.program, by, ...(typeof asked.currency === "string" && { currency: journal.currency }) };
  const href = (next: Record<string, string>) => `${PATH}?${new URLSearchParams({ ...query, month: month.id, ...next })}`;
  const parts = files(journal, books.program);
  const needed = missing(journal, books);
  const file = (part: number) => `/dashboard/reports/csv/books?${new URLSearchParams({ ...query, currency: journal.currency, month: month.id, part: String(part + 1) })}`;

  return (
    <>
      <PageHeader title="Accounting" description="Your month as entries for Xero or QuickBooks: sales, refunds, tax, tips and fees, each in its own account." />
      <ReportNav />
      <div className="flex flex-wrap items-center gap-3">
        <Programs program={books.program} hrefs={Object.fromEntries((Object.keys(PROGRAMS) as Program[]).map((id) => [id, href({ program: id })])) as Record<Program, string>} />
        <MonthPicker month={month} today={today} path={PATH} query={query} />
      </div>
      <Tally aria-label="File">
        <div>
          <h2 className="text-muted-foreground text-sm">
            {name} for {program}
          </h2>
          <p className="font-display mt-2 text-[2.1rem] leading-[1.06] text-balance md:text-[2.75rem]">{headline(journal.data.length, by, name, needed.length === 0)}</p>
          <p className="text-muted-foreground mt-3 max-w-xl text-pretty">
            {month.over ? "Every entry balances and adds up to your statement." : `${name} is not over yet. Wait for the last day before you bring it in, or it will be there twice.`}
          </p>
        </div>
        <div className="md:justify-self-end">
          {needed.length > 0 ? (
            <p className="text-pretty">
              First choose an account for {listed(needed.map((label) => label[0].toLowerCase() + label.slice(1)))}{" "}
              <a href="#accounts" className="underline underline-offset-4">
                below
              </a>
              .
            </p>
          ) : (
            parts.length > 0 && (
              <div className="flex flex-wrap gap-3 md:justify-end">
                {parts.map((entries, i) => (
                  <Button key={file(i)} asChild size="lg">
                    <a href={file(i)} download>
                      <Download aria-hidden />
                      {parts.length === 1 ? "Download the file" : rangeText(entries[0].day, entries[entries.length - 1].day, today)}
                    </a>
                  </Button>
                ))}
              </div>
            )
          )}
          <p className="text-muted-foreground mt-4 text-sm md:text-right">
            One entry for {by === "day" ? "each day" : "the whole month"}.{" "}
            <Link href={href({ by: by === "day" ? "month" : "day" })} scroll={false} className="text-foreground underline underline-offset-4">
              {by === "day" ? "Make it one for the month" : "Make it one a day"}
            </Link>
          </p>
        </div>
      </Tally>
      {journal.data.length > 0 && <Totals journal={journal} name={name} accounts={books.accounts} program={books.program} />}
      <Steps program={books.program} />
      <BooksForm key={`${books.program}${JSON.stringify(books.accounts)}`} books={books} mayEdit={can(team, "account.manage")} needed={needed} />
    </>
  );
}

const listed = (words: string[]) => (words.length < 2 ? words.join("") : `${words.slice(0, -1).join(", ")} and ${words[words.length - 1]}`);

function headline(count: number, by: string, month: string, ready: boolean): string {
  if (count === 0) return `Nothing to enter for ${month}`;
  return `${by === "month" ? "One entry" : `${count} ${count === 1 ? "day" : "days"}`}${ready ? ", ready" : ""} to bring in`;
}

// The month's entries added up, so an owner sees what will land where.
function Totals({ journal, name, accounts, program }: { journal: Journal; name: string; accounts: Record<string, string>; program: Program }) {
  const sums = new Map<string, { label: string; account: string; amount: number }>();
  const place = ({ account }: JournalLine) => ACCOUNTS.findIndex(([key]) => key === account);
  for (const line of journal.data.flatMap(({ lines }) => lines).sort((a, b) => place(a) - place(b))) {
    const label = lineLabel(line);
    const sum = sums.get(label) ?? { label, account: accounts[line.account], amount: 0 };
    sum.amount += line.amount;
    sums.set(label, sum);
  }
  const rows = [...sums.values()];
  const money = (amount: number) => (amount > 0 ? restMoney(amount, journal.currency) : "");
  const all = rows.reduce((sum, { amount }) => sum + Math.max(0, amount), 0);
  return (
    <Card className="min-w-0 gap-4">
      <CardHeader>
        <CardTitle>What goes in for {name}</CardTitle>
        <CardDescription>All entries added up. Both sides come to the same amount.</CardDescription>
      </CardHeader>
      <Table data-testid="books">
        <TableHeader>
          <TableRow>
            <TableHead>What</TableHead>
            <TableHead className="max-md:hidden">{program === "xero" ? "Account code" : "Account"}</TableHead>
            <TableHead className="text-right">Debit</TableHead>
            <TableHead className="text-right">Credit</TableHead>
          </TableRow>
        </TableHeader>
        <TableBody>
          {rows.map(({ label, account, amount }) => (
            <TableRow key={label}>
              <TableCell className="py-3.5 font-medium whitespace-normal">
                {label}
                <span className="text-muted-foreground block text-xs font-normal md:hidden">{account || "No account yet"}</span>
              </TableCell>
              <TableCell className={cn("text-muted-foreground max-md:hidden", !account && "italic")}>{account || "Not chosen yet"}</TableCell>
              <TableCell className="tabular text-right">{money(amount)}</TableCell>
              <TableCell className="tabular text-right">{money(-amount)}</TableCell>
            </TableRow>
          ))}
          <TableRow className="font-semibold">
            <TableCell className="py-3.5">Total</TableCell>
            <TableCell className="max-md:hidden" />
            <TableCell className="tabular text-right">{money(all)}</TableCell>
            <TableCell className="tabular text-right">{money(all)}</TableCell>
          </TableRow>
        </TableBody>
      </Table>
    </Card>
  );
}

const STEPS: Record<Program, string[]> = {
  xero: ["In Xero, open Accounting, then Manual journals, and choose Import.", "Pick the file. The entries arrive as drafts, so you can look before you post them.", "When a payout reaches your bank, record it as a transfer from your jwallet balance account."],
  quickbooks: ["In QuickBooks, open Settings, then Import data, and choose Journal entries.", "Pick the file and the date format MM/DD/YYYY. The columns already have the right names.", "When a payout reaches your bank, record it as a transfer from your jwallet balance account."],
};

function Steps({ program }: { program: Program }) {
  return (
    <section aria-labelledby="bring-in" className="space-y-4">
      <h2 id="bring-in" className="font-display text-2xl">
        How to bring it in
      </h2>
      <ol className="grid gap-6 md:grid-cols-3">
        {STEPS[program].map((step, i) => (
          <li key={step} className="border-t pt-4 text-pretty">
            <span aria-hidden className="tabular text-primary mb-2 block text-3xl font-semibold tracking-tight">{i + 1}</span>
            {step}
          </li>
        ))}
      </ol>
    </section>
  );
}
