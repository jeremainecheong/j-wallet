"use client";

import { useState } from "react";
import { decideReview } from "@/app/(ops)/risk/actions";
import { Form } from "@/components/Form";
import { Loader2 } from "@/components/icons";
import { FormError } from "@/components/merchant/formState";
import { useToastAction } from "@/components/team/useToastAction";
import { Button } from "@/components/ui/button";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { consequences, type Remember, type RiskReview } from "@/lib/ops/risk";
import { cn } from "@/lib/utils";

type Choice = "approve" | "decline";
const LABELS: Record<Choice, string> = { approve: "It is fine", decline: "It is fraud" };
const TRUST: Partial<Record<Remember, string>> = { buyer: "Always trust this customer, except from a new browser", merchant: "Always let this shop's payouts through" };
const BLOCK: Record<Remember, string> = {
  buyer: "Stop this customer from now on",
  merchant: "Stop everything to and from this shop",
  card: "Stop this card from now on",
  device: "Stop this browser from now on",
};

// Two choices, each saying what it does to the money before anybody presses it.
export function DecideReview({ review }: { review: Pick<RiskReview, "id" | "operation" | "amountMinor" | "currency" | "rememberable"> }) {
  const [choice, setChoice] = useState<Choice | null>(null);
  const [state, action, pending] = useToastAction(decideReview, ({ status }) => (status === "APPROVED" ? "Settled: it was fine" : "Settled: it was fraud"));
  const means = consequences(review);
  const words = choice === "approve" ? TRUST : BLOCK;
  const kinds = review.rememberable.filter((kind) => words[kind]);
  return (
    <Form action={action} className="grid gap-5">
      <input type="hidden" name="id" value={review.id} />
      <fieldset className="grid gap-3 sm:grid-cols-2 xl:grid-cols-1">
        <legend className="sr-only">Was it fraud?</legend>
        {(Object.keys(LABELS) as Choice[]).map((value) => (
          <label
            key={value}
            className={cn(
              "has-focus-visible:ring-ring/50 cursor-pointer rounded-[1.25rem] border p-4 transition-colors has-focus-visible:ring-[3px]",
              choice === value ? "border-primary bg-accent" : "hover:bg-accent/40",
            )}
          >
            <input type="radio" name="decision" value={value} checked={choice === value} onChange={() => setChoice(value)} className="sr-only" />
            <span className="block font-medium">{LABELS[value]}</span>
            <span className="text-muted-foreground mt-1 block text-sm text-pretty">{means[value]}</span>
          </label>
        ))}
      </fieldset>
      {choice && (
        <>
          {kinds.length > 0 && (
            <fieldset className="grid gap-2.5" key={choice}>
              <legend className="mb-2 text-sm font-medium">Remember it</legend>
              {kinds.map((kind) => (
                <label key={kind} className="flex items-center gap-2.5 text-sm">
                  <input type="checkbox" name={`remember_${choice}`} value={kind} className="accent-primary size-4" />
                  {words[kind]}
                </label>
              ))}
            </fieldset>
          )}
          <div className="grid gap-2">
            <Label htmlFor="review-note">Note for the next person</Label>
            <Textarea id="review-note" name="note" maxLength={500} rows={2} placeholder="What made you sure" />
          </div>
          <FormError state={state} />
          <Button type="submit" disabled={pending} variant={choice === "decline" ? "destructive" : "default"} className="justify-self-start">
            {pending && <Loader2 className="animate-spin" />}
            {choice === "approve" ? "Settle as fine" : "Settle as fraud"}
          </Button>
        </>
      )}
    </Form>
  );
}
