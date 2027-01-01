"use client";

// The buyer's saved cards in their pocket: pull one out, choose which pays first, remove one, add one.
import { Loader2, Plus } from "@/components/icons";
import { useRef, useState } from "react";
import { useOnce } from "@/components/buyer/useOnce";
import { toast } from "sonner";
import { brandName } from "@/components/buyer/CardBrand";
import { CardEntry, type CardEntryHandle } from "@/components/buyer/CardEntry";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from "@/components/ui/dialog";
import { Skeleton } from "@/components/ui/skeleton";
import { SavedCards as SavedCardStack } from "@/components/wallet/SavedCards";
import { SAVE_CARD_MUTATION, type SaveCardData, type SaveCardVariables, type SavedCard } from "@/graphql/cards";
import { graphql } from "@/lib/graphql";
import { BankSection } from "./BankSection";
import { Nothing, ViewHeader } from "./parts";
import type { Bank } from "./useBank";
import type { SavedCards } from "./useSavedCards";

export function CardsView({
  hasAccount,
  saved,
  bank,
  onBankChanged,
}: {
  hasAccount: boolean;
  saved: SavedCards;
  bank: Bank;
  onBankChanged: () => void;
}) {
  const { cards, failed, pending, change, add } = saved;
  const [picked, setPicked] = useState<string | null>(null);
  const card = cards?.find((c) => c.id === picked) ?? cards?.find((c) => c.isDefault) ?? cards?.[0];

  return (
    <div className="lg:grid lg:grid-cols-[28.75rem_minmax(0,1fr)] lg:gap-x-18">
      <div className="space-y-6">
        <ViewHeader title="Cards and banks" note={card && "Tap a card to pull it out. The one that pays first is already picked at checkout."} />
        {!hasAccount ? (
          <Nothing art="card" title="Sign in to save a card">
            Use your email, and pay in one tap from then on.
          </Nothing>
        ) : failed ? (
          <Nothing art="card" title="Your cards did not load">
            Refresh to try again.
          </Nothing>
        ) : cards === null ? (
          <Skeleton className="h-96 rounded-[1.75rem]" />
        ) : (
          <>
            {card ? (
              <div className="-mx-1.5 lg:mx-0">
                <SavedCardStack cards={cards} selected={card.id} onSelect={setPicked}>
                  <span className="min-w-0 flex-1 truncate text-lg font-semibold">
                    {brandName(card.brand)} •••• {card.last4}
                  </span>
                  {!card.isDefault && (
                    <Button size="sm" disabled={pending !== null} onClick={() => void change(card, "default")}>
                      Pay first
                    </Button>
                  )}
                  <RemoveCard card={card} busy={pending !== null} onRemove={() => change(card, "remove")} />
                </SavedCardStack>
              </div>
            ) : (
              <Nothing art="card" title="No saved cards yet">
                Save one to pay in one tap.
              </Nothing>
            )}
            <AddCardDialog
              onSaved={(next) => {
                add(next);
                setPicked(next.id);
              }}
            >
              <Button variant={card ? "outline" : "default"} size="xl" className="w-full">
                <Plus /> Add a card
              </Button>
            </AddCardDialog>
          </>
        )}
      </div>
      {hasAccount && (
        <div className="mt-11 space-y-11 lg:mt-3">
          <BankSection bank={bank} cards={cards ?? []} onChanged={onBankChanged} />
        </div>
      )}
    </div>
  );
}

function RemoveCard({ card, busy, onRemove }: { card: SavedCard; busy: boolean; onRemove: () => Promise<void> }) {
  const [open, setOpen] = useState(false);
  const name = `${brandName(card.brand)} ending ${card.last4}`;
  return (
    <Dialog open={open} onOpenChange={(next) => !busy && setOpen(next)}>
      <DialogTrigger asChild>
        <Button variant="ghost" size="sm" className="text-inherit ring-1 ring-current/25 ring-inset hover:bg-black/8 hover:text-inherit" disabled={busy} aria-label={`Remove ${name}`}>
          Remove
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-sm">
        <DialogHeader>
          <DialogTitle>Remove this card?</DialogTitle>
          <DialogDescription>{name} leaves your wallet. You can add it again any time.</DialogDescription>
        </DialogHeader>
        <DialogFooter>
          <Button variant="outline" size="lg" onClick={() => setOpen(false)} disabled={busy}>
            Keep it
          </Button>
          <Button
            variant="destructive"
            size="lg"
            disabled={busy}
            onClick={async () => {
              await onRemove();
              setOpen(false);
            }}
          >
            {busy && <Loader2 className="animate-spin" />}
            Remove card
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

function AddCardDialog({ onSaved, children }: { onSaved: (card: SavedCard) => void; children: React.ReactNode }) {
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const entry = useRef<CardEntryHandle>(null);
  const [ready, setReady] = useState(false);
  const once = useOnce();
  const key = useRef<{ pm: string; key: string } | null>(null);

  async function save() {
    setBusy(true);
    setError(null);
    try {
      const method = await entry.current?.paymentMethod();
      if (!method || "error" in method) return setError(method?.error ?? "Card entry is not ready.");
      if (key.current?.pm !== method.id) key.current = { pm: method.id, key: crypto.randomUUID() };
      const { savePaymentMethod } = await graphql<SaveCardData, SaveCardVariables>(SAVE_CARD_MUTATION, {
        input: {
          stripePaymentMethodId: method.id,
          idempotencyKey: key.current.key,
        },
      });
      const [refusal] = savePaymentMethod.errors;
      if (refusal?.code !== "RETRY") key.current = null;
      if (refusal || !savePaymentMethod.paymentMethod) return setError(refusal?.message ?? "Could not save the card.");
      const card = savePaymentMethod.paymentMethod;
      onSaved(card);
      toast.success(`Saved ${brandName(card.brand)} ending ${card.last4}`);
      setOpen(false);
    } catch (err) {
      setError(`${err instanceof Error ? err.message : "Something went wrong."} You can safely try again.`);
    } finally {
      setBusy(false);
    }
  }

  return (
    <Dialog
      open={open}
      onOpenChange={(next) => {
        if (busy) return;
        setOpen(next);
        if (!next) setError(null);
      }}
    >
      <DialogTrigger asChild>{children}</DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <form
          onSubmit={(event) => {
            event.preventDefault();
            once(save);
          }}
          noValidate
          className="grid gap-4"
        >
          <DialogHeader>
            <DialogTitle>Add a card</DialogTitle>
            <DialogDescription>
              Stripe keeps the card number. jwallet stores only the brand, last four digits and expiry.
            </DialogDescription>
          </DialogHeader>
          <CardEntry ref={entry} disabled={busy} onReady={setReady} />
          {error && (
            <Alert variant="destructive">
              <AlertDescription>{error}</AlertDescription>
            </Alert>
          )}
          <DialogFooter>
            <Button type="submit" disabled={busy || !ready} size="lg" className="w-full">
              {busy && <Loader2 className="animate-spin" />}
              Save card
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  );
}
