// What the wallet says about money from a bank. Pure functions over what the API answers.
import type { BankFunding } from "@/graphql/bank";
import type { ActivityEntry } from "@/graphql/wallet";
import type { Money } from "./money";

// Pretend banks for the sandbox, each with Stripe's test account behind it.
export const TEST_BANKS = [
  { id: "pm_usBankAccount_success", bank: "Harbor Bank", last4: "6789", note: "Pays on time" },
  { id: "pm_usBankAccount_insufficientFunds", bank: "Fieldstone Credit Union", last4: "2227", note: "Has too little money, so payments come back" },
  { id: "pm_usBankAccount_accountClosed", bank: "Oakline Savings", last4: "1113", note: "Was closed, so payments come back" },
  { id: "pm_usBankAccount_dispute", bank: "Northgate Bank", last4: "5559", note: "Pays, then takes the money back" },
] as const;

const minor = (money: Money) => BigInt(money.amountMinor);
const least = (a: bigint, b: bigint) => (a < b ? a : b);
const money = (amount: bigint, currency: string): Money => ({ amountMinor: amount.toString(), currency });

// A calendar day such as "2027-01-05" in words. It has no time zone, so it is never read as midnight UTC.
export function dayInWords(iso: string, now = new Date()): string {
  const [year, month, day] = iso.split("-").map(Number);
  return new Date(year, month - 1, day).toLocaleDateString("en-US", {
    weekday: "short",
    month: "short",
    day: "numeric",
    ...(Math.abs(year - now.getFullYear()) > 1 ? { year: "numeric" } : {}),
  });
}

// How a top-up splits into what shops can be paid with at once and what comes when the bank pays.
export function split(amount: Money, instantLeft: Money): { now: Money; later: Money } {
  const now = least(minor(amount), minor(instantLeft));
  return { now: money(now, amount.currency), later: money(minor(amount) - now, amount.currency) };
}

// What can be sent to a person: not what the bank has yet to pay, and nothing while money is owed.
export function sendable(available: Money, bank: Pick<BankFunding, "held" | "owed"> | null): Money {
  if (!bank) return available;
  const left = minor(available) - minor(bank.held) - minor(bank.owed);
  return money(left > BigInt(0) ? left : BigInt(0), available.currency);
}

export const isZero = (amount: Money) => minor(amount) === BigInt(0);

// One quiet suggestion, for someone who tops up by card and has never linked a bank.
export function suggestsBank(entries: ActivityEntry[] | null, bank: BankFunding | null): boolean {
  if (!entries || !bank || bank.accounts.length > 0 || !isZero(bank.owed) || bank.incoming.length > 0 || bank.unpaid.length > 0) return false;
  return entries.some((entry) => entry.kind === "CARD_TOP_UP");
}
