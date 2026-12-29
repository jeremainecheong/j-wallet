// A month of the wallet as a PDF or a spreadsheet. Pure functions over what the API answers.
import type { StatementMonth } from "@/graphql/statements";
import type { ActivityEntry, ActivityKind } from "@/graphql/wallet";
import { csv, csvText } from "./csv";
import { formatMoney, type Money } from "./money";
import { minorToDecimal } from "./ops/format";
import { monthTitle } from "./spending";
import { fit, PAGE, Pdf, writable } from "./pdf";

const NAMES: Record<ActivityKind, string> = {
  TEST_FUNDS: "Test money",
  CARD_TOP_UP: "Top-up by card",
  BANK_TOP_UP: "Top-up from bank",
  TOP_UP_RETURNED: "Top-up returned",
  OWED_REPAID: "Paid back",
  TRANSFER_SENT: "Sent",
  TRANSFER_RECEIVED: "Received",
  ORDER_PAYMENT: "Purchase",
  PAYMENT_RELEASED: "Payment released",
  REFUND: "Refund",
  CARD_PAYMENT: "Purchase by card",
  CARD_REFUND: "Refund to card",
  PREPAID_PAYMENT: "Purchase, paid ahead",
  PREPAID_REFUND: "Refund, to spend there",
  POT_DEPOSIT: "Into a pot",
  POT_WITHDRAWAL: "Out of a pot",
  ROUND_UP: "Round-ups",
  OTHER: "Other",
};

// A card, gift card or deal paid and was paid back: listed, but the balance did not move.
const onBalance = ({ kind }: ActivityEntry) => !["CARD_PAYMENT", "CARD_REFUND", "PREPAID_PAYMENT", "PREPAID_REFUND"].includes(kind);

const who = (entry: ActivityEntry) => entry.merchantName ?? entry.counterpartyEmail ?? entry.potName ?? entry.bankName ?? "";
const details = ({ orderReference, note, cardBrand, cardLast4, bankLast4 }: ActivityEntry) =>
  [note, orderReference, cardLast4 && `${cardBrand ?? "card"} ending ${cardLast4}`, bankLast4 && `account ending ${bankLast4}`].filter(Boolean).join(", ");

export type StatementRow = { entry: ActivityEntry; at: Date; balance: Money | null };

// Oldest first, with the balance after each. The last one is the closing balance when nothing is missing.
export function statementRows({ opening }: StatementMonth, entries: ActivityEntry[]): StatementRow[] {
  let balance = BigInt(opening.amountMinor);
  return [...entries].reverse().map((entry) => {
    if (onBalance(entry)) balance += BigInt(entry.amount.amountMinor);
    return { entry, at: new Date(entry.createdAt), balance: onBalance(entry) ? { ...opening, amountMinor: balance.toString() } : null };
  });
}

export function addsUp(month: StatementMonth, rows: StatementRow[]): boolean {
  const last = rows.findLast(({ balance }) => balance)?.balance ?? month.opening;
  return last.amountMinor === month.closing.amountMinor;
}

const plain = ({ amountMinor, currency }: Money) => minorToDecimal(amountMinor, currency);
const two = (n: number) => String(n).padStart(2, "0");
const day = (at: Date) => `${at.getFullYear()}-${two(at.getMonth() + 1)}-${two(at.getDate())}`;

export function statementCsv(rows: StatementRow[]): string {
  const head = ["Date", "Time", "What", "With", "Details", "Amount", "Balance", "Currency", "Paid by card"];
  const lines = rows.map(({ entry, at, balance }) => [
    day(at),
    `${two(at.getHours())}:${two(at.getMinutes())}`,
    NAMES[entry.kind],
    csvText(who(entry)),
    csvText(details(entry)),
    plain(entry.amount),
    balance ? plain(balance) : "",
    entry.amount.currency,
    onBalance(entry) ? "" : "yes",
  ]);
  return csv([head, ...lines]);
}

const LEFT = 48;
const RIGHT = PAGE.width - LEFT;
const AMOUNT = 460;
const BOTTOM = PAGE.height - 72;

export function statementPdf(month: StatementMonth, rows: StatementRow[], owner: { email: string | null; walletId: string }, now: Date): string {
  const title = monthTitle(month.month);
  const over = new Date(month.endsAt) <= now;
  const date = (at: Date) => at.toLocaleDateString("en-US", { month: "short", day: "numeric", year: "numeric" });
  const pdf = new Pdf(`jwallet statement, ${title}`);
  let y = 0;

  const columns = () => {
    for (const [name, x, align] of [["Date", LEFT, "left"], ["What", LEFT + 52, "left"], ["Amount", AMOUNT, "right"], ["Balance", RIGHT, "right"]] as const) {
      pdf.text(name, x, y, { size: 8, gray: 0.45, align });
    }
    pdf.line(LEFT, y + 6, RIGHT, 0.6);
    y += 22;
  };

  pdf.addPage();
  pdf.text("jwallet", LEFT, 64, { size: 18, bold: true });
  pdf.text("Statement", RIGHT, 64, { size: 10, gray: 0.45, align: "right" });
  pdf.text(title, LEFT, 104, { size: 22, bold: true });
  const until = over ? new Date(new Date(month.endsAt).getTime() - 1) : now;
  pdf.text(`${date(new Date(month.startsAt))} to ${date(until)}${over ? "" : ", month not over yet"}`, LEFT, 122, { gray: 0.45 });
  pdf.text(fit(owner.email ?? "Sandbox guest", 9, 240), RIGHT, 104, { align: "right" });
  pdf.text(`Wallet ${owner.walletId}`, RIGHT, 122, { size: 8, gray: 0.45, align: "right" });

  const figures: [string, Money][] = [
    ["Balance at the start", month.opening],
    ["Money in", month.moneyIn],
    ["Money out", month.moneyOut],
    [over ? "Balance at the end" : "Balance now", month.closing],
  ];
  pdf.line(LEFT, 146, RIGHT, 0.6);
  figures.forEach(([name, amount], i) => {
    const x = LEFT + (i * (RIGHT - LEFT)) / 4;
    pdf.text(name, x, 164, { size: 8, gray: 0.45 });
    pdf.text(formatMoney(amount), x, 181, { size: 13, bold: true });
  });
  pdf.line(LEFT, 196, RIGHT, 0.6);
  y = 214;
  if (month.saved.amountMinor !== "0") {
    pdf.text(`Also ${formatMoney(month.saved)} in savings pots ${over ? "at the end" : "now"}, not part of the balance.`, LEFT, y, { gray: 0.3 });
    y += 24;
  } else y += 6;

  columns();
  if (rows.length === 0) pdf.text("Nothing moved this month.", LEFT, y, { gray: 0.45 });
  let last = "";
  for (const { entry, at, balance } of rows) {
    const small = [balance ? "" : "Paid by card, not from the balance", details(entry)].filter(Boolean).join(". ");
    const height = small ? 27 : 17;
    if (y + height > BOTTOM) {
      pdf.addPage();
      y = 64;
      last = "";
      columns();
    }
    const today = at.toLocaleDateString("en-US", { month: "short", day: "numeric" });
    if (today !== last) pdf.text(today, LEFT, y);
    last = today;
    pdf.text(fit([NAMES[entry.kind], who(entry)].filter(Boolean).join(", "), 9, 290), LEFT + 52, y);
    if (small) pdf.text(fit(small, 7.5, 300), LEFT + 52, y + 10.5, { size: 7.5, gray: 0.45 });
    pdf.text(formatMoney(entry.amount), AMOUNT, y, { align: "right", gray: balance ? 0 : 0.45 });
    if (balance) pdf.text(formatMoney(balance), RIGHT, y, { align: "right" });
    y += height;
  }

  const strange = rows.some(({ entry }) => !writable(`${who(entry)}${details(entry)}`));
  for (let page = 0; page < pdf.pageCount; page++) {
    const foot = strange ? "Some names use letters this page cannot show. The spreadsheet has them. Test money only." : "Test money only. jwallet is a demonstration.";
    pdf.text(foot, LEFT, PAGE.height - 36, { size: 7.5, gray: 0.45 }, page);
    pdf.text(`Page ${page + 1} of ${pdf.pageCount}`, RIGHT, PAGE.height - 36, { size: 7.5, gray: 0.45, align: "right" }, page);
  }
  return pdf.toString();
}
