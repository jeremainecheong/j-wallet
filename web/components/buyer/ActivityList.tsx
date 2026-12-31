"use client";

// The wallet statement as a list: one row per ledger movement, with who or
// what it was for, when, and a signed amount.
import { ArtIcon } from "@/components/art-icons";
import { ArrowDownLeft, ArrowUpRight, CircleDashed, CircleDollarSign, CreditCard, Landmark, Plus, RotateCcw, Undo2, type Icon } from "@/components/icons";
import type { ActivityEntry } from "@/graphql/wallet";
import { formatMoney } from "@/lib/money";
import { cn } from "@/lib/utils";
import { brandName } from "./CardBrand";
import { MerchantAvatar } from "./MerchantAvatar";

// card: settled on a card, so the row is history only and the balance did not move.
type Look = { title: string; detail: string | null; icon?: Icon; coin?: string; tint?: string; card?: boolean };

const TINTS = {
  emerald: "bg-foreground/5 text-foreground",
  sky: "bg-foreground/5 text-foreground",
  teal: "bg-foreground/5 text-foreground",
  amber: "bg-foreground/5 text-muted-foreground",
  slate: "bg-foreground/5 text-muted-foreground",
} as const;

const shortId = (id: string) => `${id.slice(0, 8)}…`;
const counterparty = (entry: ActivityEntry) =>
  entry.counterpartyEmail ?? (entry.counterpartyId ? shortId(entry.counterpartyId) : null);
const cardLabel = (entry: ActivityEntry) =>
  entry.cardLast4 ? `${brandName(entry.cardBrand ?? "card")} •••• ${entry.cardLast4}` : null;
const bankLabel = (entry: ActivityEntry) => (entry.bankName ? `${entry.bankName} •••• ${entry.bankLast4}` : null);
const orderLabel = (entry: ActivityEntry) =>
  entry.orderReference ?? (entry.orderId ? `Order #${entry.orderId.slice(0, 8)}` : null);

export function describe(entry: ActivityEntry): Look {
  const merchant = entry.merchantName ?? "a merchant";
  switch (entry.kind) {
    case "TEST_FUNDS":
      return { title: "Test funds", detail: "Sandbox money", icon: Plus, tint: TINTS.emerald };
    case "CARD_TOP_UP":
      return { title: "Card top-up", detail: "Added from a card", icon: CreditCard, tint: TINTS.sky };
    case "TRANSFER_SENT":
      return {
        title: entry.note ?? "Sent",
        detail: counterparty(entry) ? `To ${counterparty(entry)}` : null,
        icon: ArrowUpRight,
        tint: TINTS.teal,
      };
    case "TRANSFER_RECEIVED":
      return {
        title: entry.note ?? "Received",
        detail: counterparty(entry) ? `From ${counterparty(entry)}` : null,
        icon: ArrowDownLeft,
        tint: TINTS.teal,
      };
    case "ORDER_PAYMENT":
      return {
        title: entry.merchantName ?? "Order payment",
        detail: entry.reward ? `${orderLabel(entry) ?? "Order"}, reward used` : orderLabel(entry),
        coin: entry.merchantName ?? "?",
      };
    case "CARD_PAYMENT":
      return {
        title: entry.merchantName ?? "Card payment",
        detail: cardLabel(entry) ?? "Paid by card",
        coin: entry.merchantName ?? "?",
        card: true,
      };
    case "CARD_REFUND": {
      const card = cardLabel(entry) ?? "your card";
      return {
        title: `Refund from ${merchant}`,
        detail: entry.pending ? `On its way to ${card}` : `Back to ${card}`,
        coin: entry.merchantName ?? "?",
        card: true,
      };
    }
    case "PREPAID_PAYMENT":
      return { title: entry.merchantName ?? "Purchase", detail: "From what you paid ahead", coin: entry.merchantName ?? "?" };
    case "PREPAID_REFUND":
      return { title: `Refund from ${merchant}`, detail: "Back to spend there", coin: entry.merchantName ?? "?" };
    case "PAYMENT_RELEASED":
      return { title: `Returned by ${merchant}`, detail: "Card part did not go through", icon: Undo2, tint: TINTS.slate };
    case "REFUND":
      return { title: `Refund from ${merchant}`, detail: orderLabel(entry), icon: RotateCcw, tint: TINTS.amber };
    case "BANK_TOP_UP":
      return { title: "Bank top-up", detail: bankLabel(entry), icon: Landmark, tint: TINTS.sky };
    case "TOP_UP_RETURNED":
      return { title: "Top-up came back", detail: bankLabel(entry) ?? "Returned to your card", icon: Undo2, tint: TINTS.slate };
    case "OWED_REPAID":
      return { title: "Paid back", detail: "What you owed for a top-up", icon: Undo2, tint: TINTS.slate };
    case "POT_DEPOSIT":
      return { title: entry.potName ?? "Savings", detail: "Set aside", icon: ArrowDownLeft, tint: TINTS.slate };
    case "POT_WITHDRAWAL":
      return { title: entry.potName ?? "Savings", detail: "Back to your balance", icon: ArrowUpRight, tint: TINTS.slate };
    case "ROUND_UP":
      return { title: entry.potName ?? "Savings", detail: "Round-ups", icon: CircleDollarSign, tint: TINTS.slate };
    default:
      return { title: "Balance adjustment", detail: null, icon: CircleDashed, tint: TINTS.slate };
  }
}

function when(iso: string, withDay: boolean): string {
  const at = new Date(iso);
  const time = at.toLocaleTimeString(undefined, { hour: "numeric", minute: "2-digit" });
  const day = dayLabel(at);
  return withDay && day !== "Today" ? `${day}, ${time}` : time;
}

export function dayLabel(at: Date, now = new Date()): string {
  const yesterday = new Date(now);
  yesterday.setDate(now.getDate() - 1);
  if (at.toDateString() === now.toDateString()) return "Today";
  if (at.toDateString() === yesterday.toDateString()) return "Yesterday";
  return at.toLocaleDateString(undefined, {
    weekday: "short",
    month: "short",
    day: "numeric",
    ...(at.getFullYear() === now.getFullYear() ? {} : { year: "numeric" }),
  });
}

export function groupByDay(entries: ActivityEntry[]): [string, ActivityEntry[]][] {
  const groups = new Map<string, ActivityEntry[]>();
  for (const entry of entries) {
    const day = dayLabel(new Date(entry.createdAt));
    groups.set(day, [...(groups.get(day) ?? []), entry]);
  }
  return [...groups];
}

export function signedAmount(entry: ActivityEntry): string {
  if (entry.amount.amountMinor === "0") return formatMoney(entry.amount);
  const credit = !entry.amount.amountMinor.startsWith("-");
  return `${credit ? "+" : "−"}${formatMoney({ ...entry.amount, amountMinor: entry.amount.amountMinor.replace(/^-/, "") })}`;
}

// The round mark of a row: the shop's coin, or an icon for money that moved without a shop.
export function ActivityMark({ entry, className, iconClass = "size-5" }: { entry: ActivityEntry; className?: string; iconClass?: string }) {
  const look = describe(entry);
  const Icon = look.icon;
  if (!Icon) return <MerchantAvatar name={look.coin} className={className} />;
  return (
    <span className={cn("grid size-10 shrink-0 place-items-center rounded-full", look.tint, className)}>
      <Icon className={iconClass} aria-hidden />
    </span>
  );
}

export function ActivityRow({
  entry,
  onOpen,
  withDay = false,
  i = 0,
}: {
  entry: ActivityEntry;
  onOpen: (entry: ActivityEntry) => void;
  withDay?: boolean;
  i?: number;
}) {
  const look = describe(entry);
  const credit = !entry.amount.amountMinor.startsWith("-");
  return (
    <li className="stagger-in" style={{ "--i": i } as React.CSSProperties} data-testid="activity-row">
      <button
        type="button"
        onClick={() => onOpen(entry)}
        className="pressable hover:bg-foreground/4 focus-visible:ring-ring/50 -mx-2.5 flex w-[calc(100%+(var(--spacing)*5))] items-center gap-3 big-text:flex-wrap rounded-2xl px-2.5 py-3.5 text-left outline-none focus-visible:ring-[3px]"
      >
        <span className="relative">
          <ActivityMark entry={entry} />
          {look.card && (
            <span className="bg-card text-muted-foreground ring-card absolute -right-1 -bottom-1 grid size-5 place-items-center rounded-full ring-2">
              <CreditCard className="size-3" aria-hidden />
            </span>
          )}
        </span>
        <span className="flex min-w-0 flex-1 flex-col big-text:basis-3/5">
          <span className="truncate text-sm font-medium">{look.title}</span>
          <span className="text-muted-foreground truncate text-sm">
            {[when(entry.createdAt, withDay), look.detail].filter(Boolean).join(" · ")}
          </span>
        </span>
        <span className="flex flex-col items-end big-text:w-full">
          <span
            className={cn(
              "tabular text-sm font-semibold",
              entry.pending ? "text-muted-foreground" : credit && entry.amount.amountMinor !== "0" ? "text-success" : "text-foreground",
            )}
          >
            {signedAmount(entry)}
          </span>
          {entry.pending && <span className="text-muted-foreground text-xs">Pending</span>}
        </span>
      </button>
    </li>
  );
}

// Shown when there is nothing to list.
export function EmptyActivity({ title = "No activity yet", children }: { title?: string; children?: React.ReactNode }) {
  return (
    <div className="surface flex flex-col items-center px-6 py-8 text-center">
      <ArtIcon name="receipt" className="mb-3 size-28" />
      <p className="font-medium">{title}</p>
      <p className="text-muted-foreground mt-1 max-w-xs text-sm">
        {children ?? "Add test funds or pay an order, and it shows up here."}
      </p>
    </div>
  );
}
