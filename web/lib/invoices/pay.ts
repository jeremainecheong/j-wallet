// What a customer may pay towards an invoice now. The API holds to the same rules.
import type { CustomerInvoice } from "@/graphql/invoices";
import { formatMoney, parseMoney, type Money } from "@/lib/money";

export type PayChoice = { id: "due" | "all" | "part"; label: string; amount: Money | null };
type Owed = Pick<CustomerInvoice, "remaining" | "dueNow" | "minimum" | "partPayments" | "paid" | "deposit">;

const left = ({ remaining, minimum }: Owed) => BigInt(remaining.amountMinor) - BigInt(minimum.amountMinor);

export function payChoices(invoice: Owed): PayChoice[] {
  const { remaining, dueNow, paid } = invoice;
  const started = BigInt(paid.amountMinor) > BigInt(0);
  const all: PayChoice = { id: "all", label: started ? "Everything left" : "The full amount", amount: remaining };
  const choices = dueNow.amountMinor === remaining.amountMinor ? [all] : [{ id: "due" as const, label: started ? "The rest of the deposit" : "The deposit", amount: dueNow }, all];
  // A part and what it leaves must both be amounts a card can pay.
  if (invoice.partPayments && left(invoice) >= BigInt(invoice.minimum.amountMinor)) choices.push({ id: "part", label: "Another amount", amount: null });
  return choices;
}

export function partProblem(invoice: Owed, typed: string): string | null {
  const { remaining, minimum } = invoice;
  const amount = parseMoney(typed, remaining.currency);
  if (!amount) return "Enter an amount, like 50 or 50.25.";
  const minor = BigInt(amount.amountMinor);
  if (minor === BigInt(remaining.amountMinor)) return null;
  const most = left(invoice);
  if (minor >= BigInt(minimum.amountMinor) && minor <= most) return null;
  return `Enter between ${formatMoney(minimum)} and ${formatMoney({ ...remaining, amountMinor: String(most) })}, or all ${formatMoney(remaining)}.`;
}
