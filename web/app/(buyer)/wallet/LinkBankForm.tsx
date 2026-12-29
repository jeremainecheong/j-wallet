"use client";

// Links a bank account. The sandbox offers pretend banks; the buyer's agreement to be debited is the same as for a real one.
import { AlertCircle, Landmark, Loader2 } from "@/components/icons";
import { useState } from "react";
import { toast } from "sonner";
import { ChoiceRow } from "@/components/buyer/PaymentMethodPicker";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { LINK_BANK_MUTATION, type LinkBankData, type LinkBankVariables } from "@/graphql/bank";
import { TEST_BANKS } from "@/lib/bank";
import { graphql } from "@/lib/graphql";
import { useIdempotencyKey } from "./useIdempotencyKey";

export function BankMark() {
  return (
    <span className="bg-foreground/8 grid h-7 w-11 shrink-0 place-items-center rounded-[5px]">
      <Landmark className="size-4" aria-hidden />
    </span>
  );
}

export function LinkBankForm({ onLinked, onBusy }: { onLinked: (id: string) => void; onBusy?: (busy: boolean) => void }) {
  const [picked, setPicked] = useState<(typeof TEST_BANKS)[number]>(TEST_BANKS[0]);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const keys = useIdempotencyKey();

  const working = (now: boolean) => {
    setBusy(now);
    onBusy?.(now);
  };

  async function link(event: React.FormEvent) {
    event.preventDefault();
    working(true);
    setError(null);
    try {
      const { linkBankAccount } = await graphql<LinkBankData, LinkBankVariables>(LINK_BANK_MUTATION, {
        input: { stripePaymentMethodId: picked.id, idempotencyKey: keys.keyFor(picked.id) },
      });
      const [refusal] = linkBankAccount.errors;
      if (refusal?.code !== "RETRY") keys.settle();
      if (refusal || !linkBankAccount.bankAccountId) return setError(refusal?.message ?? "Could not link the account.");
      toast.success(`Linked ${picked.bank} •••• ${picked.last4}`);
      onLinked(linkBankAccount.bankAccountId);
    } catch (err) {
      setError(`${err instanceof Error ? err.message : "Something went wrong."} You can safely try again.`);
    } finally {
      working(false);
    }
  }

  return (
    <form onSubmit={link} className="grid gap-4">
      <div className="space-y-2" role="radiogroup" aria-label="Your bank">
        {TEST_BANKS.map((bank) => (
          <ChoiceRow
            key={bank.id}
            checked={picked.id === bank.id}
            disabled={busy}
            onSelect={() => setPicked(bank)}
            label={`${bank.bank} ending ${bank.last4}. ${bank.note}`}
          >
            <BankMark />
            <span className="flex min-w-0 flex-1 flex-col">
              <span className="text-sm font-medium">
                {bank.bank} •••• {bank.last4}
              </span>
              <span className="text-muted-foreground text-sm">{bank.note}</span>
            </span>
          </ChoiceRow>
        ))}
      </div>
      <p className="text-muted-foreground text-xs text-pretty">
        By linking {picked.bank} •••• {picked.last4} you allow jwallet to take the top-ups you ask for from it, and automatic ones if you turn them
        on. This holds until you remove the account here, which you can do at any time. The banks are pretend and no real money moves.
      </p>
      {error && (
        <Alert variant="destructive">
          <AlertCircle />
          <AlertDescription>{error}</AlertDescription>
        </Alert>
      )}
      <Button type="submit" size="lg" className="w-full" disabled={busy}>
        {busy && <Loader2 className="animate-spin" />}
        Agree and link
      </Button>
    </form>
  );
}

export function LinkBankDialog({
  open,
  onOpenChange,
  onLinked,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  onLinked: () => void;
}) {
  const [busy, setBusy] = useState(false);
  return (
    <Dialog open={open} onOpenChange={(next) => !busy && onOpenChange(next)}>
      <DialogContent className="sm:max-w-md">
        <DialogHeader>
          <DialogTitle>Link your bank</DialogTitle>
          <DialogDescription>Top up for free, by hand or by itself when you run low.</DialogDescription>
        </DialogHeader>
        <LinkBankForm
          onBusy={setBusy}
          onLinked={() => {
            onLinked();
            onOpenChange(false);
          }}
        />
      </DialogContent>
    </Dialog>
  );
}
