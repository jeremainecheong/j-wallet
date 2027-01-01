import { writeFile } from "node:fs/promises";
import { describe, expect, it } from "vitest";
import type { StatementMonth } from "@/graphql/statements";
import type { ActivityEntry } from "@/graphql/wallet";
import { addsUp, statementCsv, statementPdf, statementRows } from "./statements";

const usd = (amountMinor: string) => ({ amountMinor, currency: "USD" });
const month: StatementMonth = {
  month: "2026-11",
  startsAt: new Date(2026, 10, 1).toISOString(),
  endsAt: new Date(2026, 11, 1).toISOString(),
  opening: usd("1000"),
  closing: usd("4500"),
  moneyIn: usd("5000"),
  moneyOut: usd("1500"),
  saved: usd("200"),
};
const entry = (day: number, kind: ActivityEntry["kind"], amountMinor: string, extra: Partial<ActivityEntry> = {}) =>
  ({ id: String(day), kind, amount: usd(amountMinor), createdAt: new Date(2026, 10, day, 9, 5).toISOString(), ...extra }) as ActivityEntry;
const entries = [
  entry(20, "ORDER_PAYMENT", "-1500", { merchantName: "=SUM(1)", note: null }),
  entry(12, "CARD_PAYMENT", "-9900", { merchantName: "Fern & Field", cardBrand: "visa", cardLast4: "4242" }),
  entry(3, "TRANSFER_RECEIVED", "5000", { counterpartyEmail: "maya@example.com", note: "Dinner, \"thanks\"" }),
];

describe("statements", () => {
  const rows = statementRows(month, entries);

  it("carries the balance from the first line to the closing one, past what a card paid", () => {
    expect(rows.map(({ balance }) => balance?.amountMinor)).toEqual(["6000", undefined, "4500"]);
    expect(addsUp(month, rows)).toBe(true);
    expect(addsUp(month, rows.slice(0, 1))).toBe(false);
    expect(addsUp({ ...month, closing: usd("1000") }, [])).toBe(true);
  });

  it("writes a spreadsheet where nothing typed by a person can run", () => {
    const lines = statementCsv(rows).split("\r\n");
    expect(lines[1]).toBe('2026-11-03,09:05,Received,maya@example.com,"Dinner, ""thanks""",50.00,60.00,USD,');
    expect(lines[2]).toBe("2026-11-12,09:05,Purchase by card,Fern & Field,visa ending 4242,-99.00,,USD,yes");
    expect(lines[3]).toContain(",'=SUM(1),");
  });

  it("writes a PDF with as many pages as the lines need", async () => {
    if (process.env.PDF_OUT) await writeFile(`${process.env.PDF_OUT}/statement.pdf`, statementPdf(month, rows, { email: "ines@example.com", walletId: "w-1" }, new Date(2026, 11, 29)));
    const many = statementRows(month, Array.from({ length: 90 }, () => entries[0]));
    const pages = (list: typeof rows) => /\/Count (\d+)/.exec(statementPdf(month, list, { email: "ines@example.com", walletId: "w-1" }, new Date(2026, 11, 29)))![1];
    expect([pages(rows), pages(many)]).toEqual(["1", "3"]);
  });
});
