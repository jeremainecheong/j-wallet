"use client";

import { useState } from "react";
import { Loader2 } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { restMoney } from "@/lib/merchant/format";
import type { QueueOrder } from "@/lib/store/types";
import { TillError, tillFetch } from "@/lib/till/browser";

type Props = { shop: string; order: QueueOrder | null; onClose: () => void; onCancelled: (order: QueueOrder) => void };

// Asks first: the customer gets their money back and hears about it.
export function CancelDialog({ shop, order, onClose, onCancelled }: Props) {
  const [last, setLast] = useState(order);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  // Kept while the outcome is unknown, so pressing again cannot refund twice.
  const [key, setKey] = useState("");
  if (order && order !== last) {
    setLast(order);
    setProblem(null);
    setKey("");
  }
  async function cancel(target: QueueOrder) {
    const sent = key || crypto.randomUUID();
    setKey(sent);
    setBusy(true);
    setProblem(null);
    try {
      onCancelled(await tillFetch<QueueOrder>(shop, `/orders/${target.id}`, { method: "POST", body: { cancel: true }, key: sent }));
      onClose();
    } catch (error) {
      const unsure = error instanceof TillError && error.unreachable;
      if (!unsure) setKey("");
      setProblem(unsure ? "We could not confirm this. Try again; it will not be refunded twice." : error instanceof TillError ? error.message : "Something went wrong.");
    } finally {
      setBusy(false);
    }
  }
  return (
    <Dialog open={order !== null} onOpenChange={(open) => !open && !busy && onClose()}>
      <DialogContent className="sm:max-w-md">
        {last && (
          <>
            <DialogHeader>
              <DialogTitle>Cancel order {last.number}?</DialogTitle>
              <DialogDescription>
                {last.customer} gets {restMoney(last.total - last.refunded, last.currency)} back and is told that you could not make it. Counted items go back on the shelf.
              </DialogDescription>
            </DialogHeader>
            {problem && (
              <p role="alert" className="text-destructive text-sm">
                {problem}
              </p>
            )}
            <DialogFooter>
              <Button variant="outline" disabled={busy} onClick={onClose}>
                Keep it
              </Button>
              <Button variant="destructive" disabled={busy} onClick={() => void cancel(last)}>
                {busy && <Loader2 className="animate-spin" />} Cancel and refund
              </Button>
            </DialogFooter>
          </>
        )}
      </DialogContent>
    </Dialog>
  );
}
