import "server-only";
import type { List } from "@/lib/merchant/api";
import type { Location } from "@/lib/merchant/locations";
import { currentTeam, teamApi } from "@/lib/team/api";
import type { SoldDay } from "@/lib/merchant/orders";
import type { By } from "./books";
import { addDays } from "./days";
import { readMonth, readPeriod, type Period, type PeriodId } from "./period";
import type { Books, Calendar, EntryPage, Journal, Program, ReportEmails, SalesReport, Statement } from "./types";
import { CHANNELS } from "./view";

export type Asked = Record<string, string | string[] | undefined>;

// The first of each, for an address with a name in it twice.
const single = (query: Asked) => Object.fromEntries(Object.entries(query).map(([key, value]) => [key, Array.isArray(value) ? value[0] : value])) as Record<string, string | undefined>;

async function reports<T>(path: string, query: Record<string, string | undefined> = {}): Promise<T> {
  const { organisation, merchantId } = await currentTeam();
  const given = Object.entries(query).filter((pair): pair is [string, string] => !!pair[1]);
  return teamApi<T>(`/app/organisations/${organisation.id}/${path}?${new URLSearchParams([["merchant_id", merchantId], ...given])}`);
}

export const shopCalendar = () => reports<Calendar>("reports/calendar");
export const myReportEmails = () => reports<ReportEmails>("reports/emails");
export const shopLocations = async () => (await reports<List<Location>>("locations")).data;

const currencyOf = (query: Record<string, string | undefined>) => (/^[a-z]{3}$/.test(query.currency ?? "") ? query.currency : undefined);

// The report an address asks for. Filters nobody could have chosen are left out rather than refused.
export async function askedReport(asked: Asked, { items, usual }: { items?: number; usual?: PeriodId } = {}) {
  const query = single(asked);
  query.period ??= usual;
  const { today } = await shopCalendar();
  const period: Period = readPeriod(query, today);
  const filters = {
    location: /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/.test(query.location ?? "") ? query.location : undefined,
    channel: query.channel && query.channel in CHANNELS ? query.channel : undefined,
    currency: currencyOf(query),
  };
  const report = await reports<SalesReport>("reports/sales", {
    from: period.from,
    to: period.to,
    compare_from: period.against?.from,
    compare_to: period.against?.to,
    items: items ? String(items) : undefined,
    ...filters,
  });
  const kept = { period: query.period, from: query.from, to: query.to, compare: query.compare, ...filters };
  return { report, period, filters, query: kept };
}

// Sixty days, one by one: enough for the last thirty and the thirty before. Null when it cannot be had, so that a page
// about something else still opens.
export async function soldByDay(currency: string): Promise<{ currency: string; days: SoldDay[] } | null> {
  try {
    const { today } = await shopCalendar();
    const { times } = await reports<SalesReport>("reports/sales", { from: addDays(today, -59), to: today, currency, items: "1" });
    return { currency, days: times.map((time) => ({ day: time.key, minor: time.sales, orders: time.orders, refunds: time.refunds })) };
  } catch {
    return null;
  }
}

export const entryPage = (from: string, to: string, after: string | null) => reports<EntryPage>("reports/entries", { from, to, after: after ?? undefined });

// A calendar month of the shop, and what was held for it at both ends.
export async function askedStatement(asked: Asked) {
  const query = single(asked);
  const { today } = await shopCalendar();
  const month = readMonth(query.month, today);
  const statement = await reports<Statement>("reports/statement", { from: month.from, to: month.to, currency: currencyOf(query) });
  return { statement, month, today };
}

export const isProgram = (value: string | undefined): value is Program => value === "xero" || value === "quickbooks";

// Without a program, the one the shop uses. For another, the names it starts out with.
export const shopBooks = (program?: string) => reports<Books>("reports/books", { program: isProgram(program) ? program : undefined });

export async function askedJournal(asked: Asked) {
  const query = single(asked);
  const [{ today }, books] = await Promise.all([shopCalendar(), shopBooks(query.program)]);
  const month = readMonth(query.month, today);
  const by: By = query.by === "month" ? "month" : "day";
  const journal = await reports<Journal>("reports/journal", { from: month.from, to: month.to, by, currency: currencyOf(query) });
  return { journal, books, month, by, today };
}
