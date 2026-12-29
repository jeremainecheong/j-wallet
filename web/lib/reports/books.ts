import { csv, csvText } from "@/lib/csv";
import { minorToDecimal } from "@/lib/ops/format";
import { dayText } from "./days";
import type { Books, Journal, JournalEntry, JournalLine, Program } from "./types";

export const PROGRAMS: Record<Program, string> = { xero: "Xero", quickbooks: "QuickBooks" };

// The shop's own account for each kind of money, in the order an entry lists them.
export const ACCOUNTS: [key: string, label: string, hint: string][] = [
  ["balance", "Your jwallet balance", "A bank or current asset account. Payouts leave it for your bank."],
  ["sales", "Sales", "Without tax, tips and delivery."],
  ["refunds", "Refunds", "Often the same as sales."],
  ["tips", "Tips", "What customers added for your staff."],
  ["shipping", "Delivery", "What customers paid for delivery."],
  ["tax", "Sales tax", "What you owe the tax office."],
  ["gift_cards", "Gift cards", "Sold but not used yet, which you still owe."],
  ["rewards", "Rewards and extras", "What you gave away: rewards used, and extra on deals."],
  ["fees", "jwallet fees", "An expense."],
  ["disputes", "Disputes", "Money taken back by a customer's bank."],
  ["other", "Other", "Anything else that changed your balance."],
];
const LABELS = new Map(ACCOUNTS.map(([key, label]) => [key, label]));

export const lineLabel = (line: JournalLine) => (line.account === "tax" ? line.name || "Sales tax" : (LABELS.get(line.account) ?? line.account));

// What still needs an account before the file can be made.
export function missing(journal: Journal, books: Books): string[] {
  const used = new Set(journal.data.flatMap(({ lines }) => lines.map(({ account }) => account)));
  return ACCOUNTS.filter(([key]) => used.has(key) && !books.accounts[key]).map(([, label]) => label);
}

// Both programs refuse a file that is too long, and an entry must not be cut in two.
const LONGEST: Record<Program, number> = { xero: 300, quickbooks: 900 };
export function files(journal: Journal, program: Program): JournalEntry[][] {
  const parts: JournalEntry[][] = [];
  let length = Infinity;
  for (const entry of journal.data) {
    if (length + entry.lines.length > LONGEST[program]) {
      parts.push([]);
      length = 0;
    }
    parts[parts.length - 1].push(entry);
    length += entry.lines.length;
  }
  return parts;
}

export type By = "day" | "month";
const title = (day: string, by: By) => (by === "month" ? dayText(day, { month: "long", year: "numeric" }) : dayText(day, { month: "short", day: "numeric", year: "numeric" }));

// Without the mark csv() puts in front for Excel: these programs read it as part of the first heading.
const plain = (rows: string[][]) => csv(rows).slice(1);

// Xero's manual journals: a debit is above zero, and an entry's text and date stand on its first row only.
function xero(entries: JournalEntry[], books: Books, currency: string, by: By): string {
  const heading = ["*Narration", "*Date", "Description", "*AccountCode", "*TaxRate", "*Amount", "TrackingName1", "TrackingOption1", "TrackingName2", "TrackingOption2"];
  const rows = entries.flatMap(({ day, lines }) =>
    lines.map((line, i) => [
      i === 0 ? `jwallet, ${title(day, by)}` : "",
      // "25 Dec 2026", which reads the same in every country.
      i === 0 ? `${Number(day.slice(8))} ${dayText(day, { month: "short" })} ${day.slice(0, 4)}` : "",
      csvText(lineLabel(line)),
      csvText(books.accounts[line.account]),
      csvText(books.untaxed),
      minorToDecimal(line.amount, currency),
      "",
      "",
      "",
      "",
    ]),
  );
  return plain([heading, ...rows]);
}

function quickbooks(entries: JournalEntry[], books: Books, currency: string, by: By): string {
  const money = (amount: number) => (amount > 0 ? minorToDecimal(amount, currency) : "");
  const rows = entries.flatMap(({ day, lines }) =>
    lines.map((line) => [
      `JW-${by === "month" ? day.slice(0, 7) : day}`,
      `${day.slice(5, 7)}/${day.slice(8)}/${day.slice(0, 4)}`,
      csvText(books.accounts[line.account]),
      money(line.amount),
      money(-line.amount),
      csvText(`${lineLabel(line)}, ${title(day, by)}`),
    ]),
  );
  return plain([["Journal No", "Journal Date", "Account Name", "Debits", "Credits", "Description"], ...rows]);
}

export const booksFile = (entries: JournalEntry[], books: Books, currency: string, by: By) => (books.program === "xero" ? xero : quickbooks)(entries, books, currency, by);
