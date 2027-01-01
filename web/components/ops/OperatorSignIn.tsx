"use client";

import { useEffect } from "react";
import { signInOperator } from "@/app/ops/actions";
import { Form } from "@/components/Form";
import { AlertCircle, Loader2 } from "@/components/icons";
import { Alert, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { forgetSearch } from "@/lib/ops/customerSearch";
import { useAction } from "@/lib/reach";

export function OperatorSignIn() {
  const [state, action, pending] = useAction(signInOperator);
  // The next person at this desk may not see what the last one found.
  useEffect(forgetSearch, []);
  return (
    <>
      <div className="mb-8">
        <h1 className="font-display text-[2.35rem] leading-[0.92] md:text-[2.75rem]">Staff sign-in</h1>
        <p className="text-muted-foreground mt-3.5 text-pretty">Everything you open in the console is recorded under your name.</p>
      </div>
      <Form action={action} className="grid gap-5">
        <div className="grid gap-2">
          <Label htmlFor="ops-email">Work email</Label>
          <Input id="ops-email" name="email" type="email" autoComplete="username" required autoFocus />
        </div>
        <div className="grid gap-2">
          <Label htmlFor="ops-password">Password</Label>
          <Input id="ops-password" name="password" type="password" autoComplete="current-password" required />
        </div>
        <div className="grid gap-2">
          <Label htmlFor="ops-code">Authenticator code</Label>
          <Input
            id="ops-code"
            name="code"
            inputMode="numeric"
            autoComplete="one-time-code"
            pattern="[0-9 ]{6,7}"
            title="The six digits in your authenticator app"
            placeholder="000 000"
            className="tabular"
            required
          />
        </div>
        {state?.error && (
          <Alert variant="destructive">
            <AlertCircle />
            <AlertTitle>{state.error}</AlertTitle>
          </Alert>
        )}
        <Button type="submit" size="xl" className="mt-2 w-full" disabled={pending}>
          {pending && <Loader2 className="animate-spin" />}
          Sign in
        </Button>
      </Form>
    </>
  );
}
