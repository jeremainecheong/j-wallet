"use client";

import { useState } from "react";
import { saveProtection } from "@/app/(merchant)/dashboard/protection/actions";
import { Form } from "@/components/Form";
import { Loader2 } from "@/components/icons";
import { FormError } from "@/components/merchant/formState";
import { useToastAction } from "@/components/team/useToastAction";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Switch } from "@/components/ui/switch";
import { LEVELS, type Strictness } from "@/lib/merchant/protection";
import { minorToDecimal } from "@/lib/ops/format";
import { cn } from "@/lib/utils";

export function ProtectionForm({ strictness, guestLimit, currency }: { strictness: Strictness; guestLimit: number | null; currency: string }) {
  const [level, setLevel] = useState(strictness);
  const [limited, setLimited] = useState(guestLimit !== null);
  const [state, action, pending] = useToastAction(saveProtection, "Saved. It counts from the next payment.");
  return (
    <Form action={action} className="mt-5 grid gap-6">
      <fieldset className="grid gap-3 md:grid-cols-3">
        <legend className="sr-only">How careful should we be?</legend>
        {LEVELS.map(({ value, label, hint }) => (
          <label
            key={value}
            className={cn(
              "has-focus-visible:ring-ring/50 cursor-pointer rounded-[1.25rem] border p-5 transition-colors has-focus-visible:ring-[3px]",
              level === value ? "border-primary bg-accent ring-primary ring-1 ring-inset" : "hover:bg-accent/40",
            )}
          >
            <input type="radio" name="strictness" value={value} checked={level === value} onChange={() => setLevel(value)} className="sr-only" />
            <span className="block font-medium">{label}</span>
            <span className="text-muted-foreground mt-1 block text-sm text-pretty">{hint}</span>
          </label>
        ))}
      </fieldset>
      <div className="grid gap-4">
        <div className="flex items-center justify-between gap-4">
          <Label htmlFor="protection-limited" className="block font-normal">
            <span className="block leading-snug font-medium">Ask for a sign-in on large card payments</span>
            <span className="text-muted-foreground mt-1 block text-sm text-pretty">
              Most stolen cards are used without an account. Signing in takes one emailed code.
            </span>
          </Label>
          <Switch id="protection-limited" name="limited" checked={limited} onCheckedChange={setLimited} />
        </div>
        {limited && (
          <div className="grid max-w-60 gap-2">
            <Label htmlFor="protection-limit">Above ({currency})</Label>
            <Input
              id="protection-limit"
              name="guest_limit"
              inputMode="decimal"
              autoComplete="off"
              className="h-11"
              placeholder="100.00"
              defaultValue={guestLimit ? minorToDecimal(guestLimit, currency) : ""}
              required
            />
          </div>
        )}
      </div>
      <input type="hidden" name="currency" value={currency} />
      <FormError state={state} />
      <Button type="submit" disabled={pending} className="justify-self-start">
        {pending && <Loader2 className="animate-spin" />}
        Save
      </Button>
    </Form>
  );
}
