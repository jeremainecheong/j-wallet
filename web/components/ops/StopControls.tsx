"use client";

import { useEffect, useState } from "react";
import { toast } from "sonner";
import { allowProduct, stopProduct } from "@/app/(ops)/customers/actions";
import { Form } from "@/components/Form";
import { AlertCircle, Loader2, Undo2 } from "@/components/icons";
import { Alert, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Dialog, DialogClose, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { productWords, STOP_REASONS, type CustomerKind } from "@/lib/ops/customers";
import { useAction } from "@/lib/reach";

type Who = { kind: CustomerKind; id: string; name: string };

export function StopButton({ who, product }: { who: Who; product: string }) {
  const [open, setOpen] = useState(false);
  const words = productWords(product);
  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogTrigger asChild>
        <Button variant="outline" size="sm" aria-label={words.stop}>
          Stop
        </Button>
      </DialogTrigger>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>
            {who.name}: {words.stop.toLowerCase()}?
          </DialogTitle>
          <DialogDescription>{words.effect} It takes effect at once, and you can undo it.</DialogDescription>
        </DialogHeader>
        <StopForm who={who} product={product} done={() => setOpen(false)} />
      </DialogContent>
    </Dialog>
  );
}

// Mounted with the dialog, so every opening is a new request with its own key.
function StopForm({ who, product, done }: { who: Who; product: string; done: () => void }) {
  const [key] = useState(() => crypto.randomUUID());
  const [state, action, pending] = useAction(stopProduct);
  const words = productWords(product);
  useEffect(() => {
    if (!state?.ok) return;
    toast.success(words.stopped);
    done();
  }, [state, done, words.stopped]);

  return (
    <Form action={action} className="grid gap-5">
      <Hidden who={who} product={product} key_={key} />
      <fieldset className="grid gap-1">
        <legend className="mb-2 text-sm font-medium">Reason</legend>
        {STOP_REASONS.map((reason) => (
          <label key={reason.value} className="hover:bg-accent/60 has-checked:bg-accent flex min-h-11 cursor-pointer items-center gap-3 rounded-xl px-3 text-sm">
            <input type="radio" name="reason" value={reason.value} required className="accent-primary size-4 shrink-0" />
            {reason.label}
          </label>
        ))}
        <p className="text-muted-foreground mt-1 text-xs">They may be told this reason.</p>
      </fieldset>
      <div className="grid gap-2">
        <Label htmlFor="stop-note">Note for other staff, if there is more to say</Label>
        <Textarea id="stop-note" name="note" maxLength={500} aria-describedby="stop-note-hint" />
        <p id="stop-note-hint" className="text-muted-foreground text-xs">
          Only staff see this.
        </p>
      </div>
      <Refused state={state} />
      <DialogFooter>
        <DialogClose asChild>
          <Button type="button" variant="ghost">
            Cancel
          </Button>
        </DialogClose>
        <Button type="submit" variant="destructive" disabled={pending}>
          {pending && <Loader2 className="animate-spin" />} {words.stop}
        </Button>
      </DialogFooter>
    </Form>
  );
}

export function AllowButton({ who, product, stopId }: { who: Who; product: string; stopId: string }) {
  const [open, setOpen] = useState(false);
  const [state, action, pending] = useAction(allowProduct);
  const words = productWords(product);
  // The page drops this button with the stop, so there is nothing to close here.
  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogTrigger asChild>
        <Button variant="outline" size="sm">
          <Undo2 /> Allow again
        </Button>
      </DialogTrigger>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>Allow {who.name} again?</DialogTitle>
          <DialogDescription>{words.can}: this lifts the stop at once. It stays in their history.</DialogDescription>
        </DialogHeader>
        <Form action={action} className="grid gap-5">
          <Hidden who={who} stopId={stopId} />
          <Refused state={state} />
          <DialogFooter>
            <DialogClose asChild>
              <Button type="button" variant="ghost">
                Keep it stopped
              </Button>
            </DialogClose>
            <Button type="submit" disabled={pending}>
              {pending && <Loader2 className="animate-spin" />} Allow again
            </Button>
          </DialogFooter>
        </Form>
      </DialogContent>
    </Dialog>
  );
}

function Hidden({ who, ...rest }: { who: Who; product?: string; key_?: string; stopId?: string }) {
  const values = { kind: who.kind, id: who.id, product: rest.product, key: rest.key_, stop_id: rest.stopId };
  return Object.entries(values).map(([name, value]) => value && <input key={name} type="hidden" name={name} value={value} />);
}

function Refused({ state }: { state: Awaited<ReturnType<typeof stopProduct>> }) {
  if (!state || state.ok) return null;
  return (
    <Alert variant="destructive">
      <AlertCircle />
      <AlertTitle className="line-clamp-none">{state.error}</AlertTitle>
    </Alert>
  );
}
