import { describe, expect, it } from "vitest";
import { booksFile, files, missing } from "./books";
import type { Books, Journal } from "./types";

const journal: Journal = {
  currency: "usd",
  data: [
    {
      day: "2026-12-03",
      lines: [
        { account: "balance", name: "", amount: 1262 },
        { account: "sales", name: "", amount: -1200 },
        { account: "tax", name: "NY sales tax", amount: -100 },
        { account: "fees", name: "", amount: 38 },
      ],
    },
    {
      day: "2026-12-04",
      lines: [
        { account: "balance", name: "", amount: -500 },
        { account: "refunds", name: "", amount: 500 },
      ],
    },
  ],
};
const xero: Books = { program: "xero", accounts: { balance: "095", sales: "200", refunds: "200", tax: "820", fees: "404" }, untaxed: "Tax Exempt", saved: true };
const rows = (text: string) => text.trim().split("\r\n").map((line) => line.split(","));

describe("bookkeeping files", () => {
  it("writes Xero's manual journals, with the text and date on an entry's first row", () => {
    const [heading, ...lines] = rows(booksFile(journal.data, xero, "usd", "day"));
    expect(heading.slice(0, 6)).toEqual(["*Narration", "*Date", "Description", "*AccountCode", "*TaxRate", "*Amount"]);
    expect(booksFile(journal.data, xero, "usd", "day")).toContain('"jwallet, Dec 3, 2026",3 Dec 2026,Your jwallet balance,095,Tax Exempt,12.62');
    expect(lines.filter((line) => line[0] === "")).toHaveLength(4);
    expect(booksFile(journal.data, xero, "usd", "day")).toContain(",,NY sales tax,820,Tax Exempt,-1.00,");
  });

  it("writes QuickBooks journals with debits and credits apart", () => {
    const books: Books = { program: "quickbooks", accounts: { balance: "jwallet balance", sales: "Sales", tax: "Sales Tax Payable", fees: "Fees", refunds: "=HYPERLINK()" }, untaxed: "", saved: true };
    const text = booksFile(journal.data, books, "usd", "day");
    expect(text.startsWith("Journal No,Journal Date,Account Name,Debits,Credits,Description")).toBe(true);
    expect(text).toContain('JW-2026-12-03,12/03/2026,Sales,,12.00,"Sales, Dec 3, 2026"');
    expect(text).toContain("'=HYPERLINK()"); // a name a spreadsheet would run
    const lines = rows(text).slice(1);
    const sum = (column: number) => lines.reduce((total, line) => total + Math.round(Number(line[column]) * 100), 0);
    expect(sum(3)).toBe(sum(4));
    expect(booksFile(journal.data, books, "usd", "month")).toContain("JW-2026-12,");
  });

  it("never cuts an entry in two", () => {
    const long = { ...journal, data: Array.from({ length: 31 }, () => ({ ...journal.data[0], lines: Array.from({ length: 11 }, () => journal.data[0].lines[0]) })) };
    expect(files(long, "xero").map((part) => part.length)).toEqual([27, 4]);
    expect(files(long, "quickbooks")).toHaveLength(1);
    expect(files({ ...journal, data: [] }, "xero")).toEqual([]);
  });

  it("names the accounts still to choose, and only those in use", () => {
    expect(missing(journal, { ...xero, accounts: { ...xero.accounts, balance: "", tips: "" } })).toEqual(["Your jwallet balance"]);
  });
});
