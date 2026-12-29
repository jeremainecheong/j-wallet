"use client";

import { useActionState, useEffect } from "react";
import { signInOperator } from "@/app/ops/actions";
import { Form } from "@/components/Form";
import { AlertCircle, Loader2 } from "@/components/icons";
import { Alert, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { forgetSearch } from "@/lib/ops/customerSearch";

export function OperatorSignIn() {
  const [state, action, pending] = useActionState(signInOperator, null);
  // The next person at this desk may not see what the last one found.
  useEffect(forgetSearch, []);
  return (
    <Card>
      <CardHeader>
        <CardTitle className="text-xl">
          <h1>Staff sign-in</h1>
        </CardTitle>
        <CardDescription>Everything you open in the console is recorded under your name.</CardDescription>
      </CardHeader>
      <Form action={action}>
        <CardContent className="space-y-4">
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
        </CardContent>
        <CardFooter className="mt-6">
          <Button type="submit" className="w-full" disabled={pending}>
            {pending && <Loader2 className="animate-spin" />}
            Sign in
          </Button>
        </CardFooter>
      </Form>
    </Card>
  );
}
