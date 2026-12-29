"use client";

import { useActionState } from "react";
import { lookUp } from "@/app/(ops)/personal-data/actions";
import { Form } from "@/components/Form";
import { AlertCircle, Loader2 } from "@/components/icons";
import { ui as styles } from "@/components/ops/ui";
import { Alert, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";

export function LookUpForm() {
  const [state, action, pending] = useActionState(lookUp, null);
  return (
    <Form action={action} className="grid max-w-xl gap-4">
      <div className="grid gap-2">
        <Label htmlFor="account">Account number</Label>
        <Input id="account" name="account" required autoComplete="off" />
      </div>
      <div className="grid gap-2">
        <Label htmlFor="reason">Why do you need it?</Label>
        <Input id="reason" name="reason" required maxLength={300} autoComplete="off" placeholder="Court order, with its number" />
      </div>
      {state && "error" in state && (
        <Alert variant="destructive">
          <AlertCircle />
          <AlertTitle className="line-clamp-none">{state.error}</AlertTitle>
        </Alert>
      )}
      <Button type="submit" disabled={pending} className="justify-self-start">
        {pending && <Loader2 className="animate-spin" />} Look up
      </Button>
      {state && "found" in state && (
        <dl className={`${styles.dl} border-t pt-5`}>
          <dt>Name</dt>
          <dd>{[state.found.first_name, state.found.last_name].filter(Boolean).join(" ") || "Never given"}</dd>
          <dt>Email</dt>
          <dd>{state.found.email}</dd>
          <dt>Country</dt>
          <dd>{state.found.country || "Never given"}</dd>
          <dt>Opened</dt>
          <dd>{state.found.opened_at.slice(0, 10)}</dd>
        </dl>
      )}
    </Form>
  );
}
