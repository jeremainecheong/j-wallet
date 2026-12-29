import { unstable_rethrow } from "next/navigation";
import type { NextRequest } from "next/server";
import { csv, csvHeaders } from "@/lib/csv";
import { ApiError } from "@/lib/edge";
import { askedJournal, askedReport, askedStatement, entryPage, shopLocations } from "@/lib/reports/api";
import { booksFile, files, missing } from "@/lib/reports/books";
import { ENTRY_HEADINGS, entryRow, itemsCsv, statementCsv, taxesCsv, timesCsv } from "@/lib/reports/csv";
import { NOWHERE } from "@/lib/reports/view";
import type { Entry } from "@/lib/reports/types";

const MOST_ITEMS = 10_000;
const FILES = { times: timesCsv, items: itemsCsv, taxes: taxesCsv };

// What the reports pages show, as a file: the same days and the same part of the shop.
export async function GET(request: NextRequest, { params }: { params: Promise<{ what: string }> }): Promise<Response> {
  const { what } = await params;
  const asked = Object.fromEntries(request.nextUrl.searchParams);
  try {
    if (what === "transactions") return await transactions(asked);
    if (what === "books") return await books(asked);
    if (what === "statement") {
      const { statement, month } = await askedStatement(asked);
      return new Response(statementCsv(statement), { headers: csvHeaders(`statement-${month.id}`) });
    }
    if (!Object.hasOwn(FILES, what)) return sorry("There is no such file.", 404);
    const { report } = await askedReport({ ...asked, compare: "none" }, { items: what === "items" ? MOST_ITEMS : undefined });
    const name = { times: "sales", items: "items", taxes: "tax" }[what as keyof typeof FILES];
    return new Response(FILES[what as keyof typeof FILES](report), { headers: csvHeaders(`${name}-${report.from}-to-${report.to}`) });
  } catch (error) {
    unstable_rethrow(error);
    if (!(error instanceof ApiError)) throw error;
    return error.status === 401 ? new Response(null, { status: 303, headers: { location: "/sign-in?ended=1" } }) : sorry(error.message, error.status);
  }
}

// A month for the shop's bookkeeping program. A long one comes in parts, from 1.
async function books(asked: Record<string, string>): Promise<Response> {
  const { journal, books, month, by } = await askedJournal(asked);
  const lacking = missing(journal, books);
  if (lacking.length > 0) return sorry(`Choose an account first for: ${lacking.join(", ")}.`, 409);
  const parts = files(journal, books.program);
  const part = Number(asked.part ?? 1);
  const entries = parts[part - 1];
  if (!entries) return sorry("There is nothing to enter for these days.", 404);
  const name = `${books.program}-${month.id}${parts.length > 1 ? `-part-${part}` : ""}`;
  return new Response(booksFile(entries, books, journal.currency, by), { headers: csvHeaders(name) });
}

// Every change to the balance. It is read whole and held against the report first: a file cut short would look like missing money.
async function transactions(asked: Record<string, string>): Promise<Response> {
  const [{ report, filters }, locations] = await Promise.all([askedReport({ ...asked, compare: "none" }), shopLocations()]);
  const names = new Map(locations.map(({ id, name }) => [id, name]));
  const mine = (entry: Entry) =>
    entry.currency === report.currency && (!filters.channel || entry.channel === filters.channel) && (!filters.location || (entry.location ?? NOWHERE) === filters.location);
  const entries: Entry[] = [];
  let after: string | null = null;
  do {
    const page = await entryPage(report.from, report.to, after);
    entries.push(...page.data.filter(mine));
    after = page.next;
  } while (after);

  const net = entries.reduce((sum, entry) => sum + (entry.type === "payout" ? 0 : entry.net), 0);
  // Today goes on while the file is being made.
  if (report.to < report.today && net !== report.totals.kept) {
    console.error(`transactions of ${report.from} to ${report.to} do not add up to the report`);
    return sorry("This file is still being checked. Try again in a moment.", 503);
  }
  const rows = entries.map((entry) => entryRow(entry, report.time_zone, names));
  return new Response(csv([ENTRY_HEADINGS, ...rows]), { headers: csvHeaders(`transactions-${report.from}-to-${report.to}`) });
}

const sorry = (message: string, status: number) => new Response(message, { status, headers: { "content-type": "text/plain; charset=utf-8" } });
