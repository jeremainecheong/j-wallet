"use client";

import { ActivityMark, describe, signedAmount } from "@/components/buyer/ActivityList";
import { brandName } from "@/components/buyer/CardBrand";
import { CheckYours } from "@/components/books/CheckYours";
import { ReceiptPaper } from "@/components/buyer/ReceiptPaper";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogTitle } from "@/components/ui/dialog";
import type { ActivityEntry } from "@/graphql/wallet";
import { formatMoney } from "@/lib/money";

// STAMP covers money that is finished; a pending refund gets no seal.
const STAMP: Partial<Record<ActivityEntry["kind"], string>> = {
  ORDER_PAYMENT: "Paid",
  CARD_PAYMENT: "Paid",
  REFUND: "Refunded",
  CARD_REFUND: "Refunded",
  PREPAID_PAYMENT: "Paid",
  PREPAID_REFUND: "Refunded",
};

export function ReceiptDialog({
  entry,
  open,
  onOpenChange,
  onSendAgain,
  onSplit,
}: {
  entry: ActivityEntry;
  open: boolean;
  onOpenChange: (open: boolean) => void;
  onSendAgain: (email: string) => void;
  onSplit: (entry: ActivityEntry) => void;
}) {
  const look = describe(entry);
  const card = entry.cardLast4 ? `${brandName(entry.cardBrand ?? "card")} •••• ${entry.cardLast4}` : null;
  const person = entry.counterpartyEmail;
  const sent = entry.kind === "TRANSFER_SENT";
  const rows = [
    ["When", new Date(entry.createdAt).toLocaleString(undefined, { dateStyle: "medium", timeStyle: "short" })],
    entry.orderReference && ["Order", entry.orderReference.replace(/^order\s+/i, "")],
    entry.note && person && ["For", entry.note],
    person && [sent ? "To" : "From", person],
    entry.planned && ["Sent", "As planned"],
    entry.potName && [entry.kind === "POT_WITHDRAWAL" ? "Out of" : "Into", entry.potName],
    card && [entry.kind === "CARD_REFUND" ? "Back to" : "Paid with", card],
    entry.bankName && [entry.kind === "TOP_UP_RETURNED" ? "Back to" : "From", `${entry.bankName} •••• ${entry.bankLast4}`],
    entry.reward && [entry.kind === "REFUND" ? "Back to your reward" : "Your reward", `${entry.kind === "REFUND" ? "" : "−"}${formatMoney(entry.reward)}`],
    entry.kind === "ORDER_PAYMENT" && entry.amount.amountMinor !== "0" && ["Paid with", "jwallet balance"],
    entry.kind === "PREPAID_PAYMENT" && ["Paid with", "What you paid ahead"],
    entry.kind === "PREPAID_REFUND" && ["Back to", "What you paid ahead"],
    ["Status", entry.pending ? "On its way" : "Complete"],
  ].filter(Boolean) as [string, string][];

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="bg-muted sm:max-w-sm">
        <DialogTitle>Receipt</DialogTitle>
        <DialogDescription className="sr-only">
          {look.title}, {signedAmount(entry)}
        </DialogDescription>
        <ReceiptPaper
          name={look.title}
          coin={<ActivityMark entry={entry} className={look.coin ? "size-16 text-2xl" : "size-16 bg-neutral-900 text-white"} iconClass="size-6" />}
          amount={signedAmount(entry)}
          rows={rows}
          reference={entry.id}
          stamp={entry.pending ? undefined : STAMP[entry.kind]}
        />
        {entry.orderId && STAMP[entry.kind] === "Paid" && (
          <Button size="lg" onClick={() => onSplit(entry)}>
            Split this
          </Button>
        )}
        {person && (
          <Button size="lg" onClick={() => onSendAgain(person)}>
            {sent ? "Send again" : "Send money back"}
          </Button>
        )}
        {!entry.pending && (entry.journalId ? <CheckYours of={{ journalId: entry.journalId }} /> : entry.orderId && <CheckYours of={{ orderId: entry.orderId }} />)}
      </DialogContent>
    </Dialog>
  );
}
