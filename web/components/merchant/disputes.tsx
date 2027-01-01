"use client";

import { Form } from "@/components/Form";
import { AlertCircle, Flag, Loader2, Save, Send } from "@/components/icons";
import { useEffect, useState } from "react";
import { toast } from "sonner";
import { acceptDispute, saveDisputeEvidence } from "@/app/(merchant)/dashboard/actions";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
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
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import type { ActionResult } from "@/lib/actionResult";
import { EVIDENCE_FIELDS, LONG_FIELDS, evidenceLabel } from "@/lib/merchant/evidence";
import { useAction } from "@/lib/reach";

function Problem({ state }: { state: ActionResult<object> }) {
  if (!state || state.ok) return null;
  return (
    <Alert variant="destructive">
      <AlertCircle />
      <AlertTitle>{state.retry ? "We could not confirm this" : "That did not go through"}</AlertTitle>
      <AlertDescription>
        {state.error}
        {state.retry && " Trying again is safe."}
      </AlertDescription>
    </Alert>
  );
}

const PRIMARY = ["product_description", "customer_name", "customer_email_address", "shipping_carrier", "shipping_tracking_number", "uncategorized_text"];

export function EvidenceForm({ disputeId, evidence }: { disputeId: string; evidence: Record<string, string> }) {
  const [state, submit, pending] = useAction(saveDisputeEvidence);
  // One key per draft content; saving the same content again replays.
  const [key, setKey] = useState<string | null>(null);
  const [seen, setSeen] = useState(state);
  if (state !== seen) {
    setSeen(state);
    if (state && (state.ok || !state.retry)) setKey(null);
  }
  useEffect(() => {
    if (state?.ok) toast.success(state.submitted ? "Sent to the bank" : "Draft saved");
  }, [state]);
  const [showAll, setShowAll] = useState(() => Object.keys(evidence).some((f) => !PRIMARY.includes(f)));
  const fields = showAll ? EVIDENCE_FIELDS : EVIDENCE_FIELDS.filter((f) => PRIMARY.includes(f));

  return (
    <Form
      action={(form) => {
        const current = key ?? crypto.randomUUID();
        if (!key) setKey(current);
        form.set("idempotencyKey", current);
        submit(form);
      }}
      className="space-y-4"
    >
      <input type="hidden" name="disputeId" value={disputeId} />
      {/* Fields not shown are still sent, so a save never drops earlier evidence. */}
      {EVIDENCE_FIELDS.filter((f) => !fields.includes(f) && evidence[f]).map((f) => (
        <input key={f} type="hidden" name={`evidence.${f}`} value={evidence[f]} />
      ))}
      <div className="grid gap-4 sm:grid-cols-2">
        {fields.map((field) => (
          <div key={field} className={`grid gap-2 ${LONG_FIELDS.has(field) ? "sm:col-span-2" : ""}`}>
            <Label htmlFor={`ev-${field}`}>{evidenceLabel(field)}</Label>
            {LONG_FIELDS.has(field) ? (
              <Textarea id={`ev-${field}`} name={`evidence.${field}`} defaultValue={evidence[field] ?? ""} rows={3} maxLength={20_000} />
            ) : (
              <Input id={`ev-${field}`} name={`evidence.${field}`} defaultValue={evidence[field] ?? ""} maxLength={20_000} />
            )}
          </div>
        ))}
      </div>
      {!showAll && (
        <Button type="button" variant="link" className="px-0" onClick={() => setShowAll(true)}>
          Show more kinds of proof
        </Button>
      )}
      <Problem state={state} />
      <div className="flex flex-wrap gap-2">
        <Button type="submit" name="intent" value="save" variant="outline" disabled={pending}>
          {pending ? <Loader2 className="animate-spin" /> : <Save />} Save draft
        </Button>
        <Button type="submit" name="intent" value="submit" disabled={pending}>
          <Send /> Send to the bank
        </Button>
      </div>
      <p className="text-muted-foreground text-xs">
        You can send your answer once, and cannot change it afterwards. If you only save a draft, we send it for you an hour before the
        deadline.
      </p>
    </Form>
  );
}

export function AcceptDisputeDialog({ disputeId, amount }: { disputeId: string; amount: string }) {
  const [open, setOpen] = useState(false);
  const [state, action, pending] = useAction(acceptDispute);
  const [seen, setSeen] = useState(state);
  if (state !== seen) {
    setSeen(state);
    if (state?.ok) setOpen(false);
  }
  useEffect(() => {
    if (state?.ok) toast.success("Dispute accepted");
  }, [state]);
  return (
    <Dialog open={open} onOpenChange={(next) => !pending && setOpen(next)}>
      <DialogTrigger asChild>
        <Button variant="outline">
          <Flag /> Accept dispute
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-sm">
        <Form action={action} className="grid gap-4">
          <DialogHeader>
            <DialogTitle>Accept this dispute?</DialogTitle>
            <DialogDescription>
              The buyer keeps {amount} and you pay the dispute fee. You cannot answer later. Do this when the buyer is right.
            </DialogDescription>
          </DialogHeader>
          <input type="hidden" name="disputeId" value={disputeId} />
          <div className="grid gap-2">
            <Label htmlFor="accept-reason">Note (optional)</Label>
            <Input id="accept-reason" name="reason" placeholder="Customer did not receive the item" />
          </div>
          <Problem state={state} />
          <DialogFooter>
            <Button type="submit" variant="destructive" disabled={pending}>
              {pending && <Loader2 className="animate-spin" />}
              Accept and give up {amount}
            </Button>
          </DialogFooter>
        </Form>
      </DialogContent>
    </Dialog>
  );
}
