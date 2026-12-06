"use client";

import { Loader2 } from "lucide-react";
import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { DEMO_SIGN_IN_MUTATION, type DemoSignInData, type DemoSignInVariables } from "@/graphql/checkout";
import { saveBuyerToken } from "@/lib/buyerSession";
import { graphql } from "@/lib/graphql";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// Sandbox sign-in through edge_api's demoSignIn. A real deployment would use
// a login flow that sets an httpOnly cookie.
export function SignInCard({ title, onSignedIn }: { title: string; onSignedIn: () => void }) {
  const [buyerId, setBuyerId] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function signIn(event: React.FormEvent) {
    event.preventDefault();
    const id = buyerId.trim();
    if (id && !UUID.test(id)) {
      setError("A buyer id looks like 00000000-0000-0000-0000-000000000000. Leave it blank for a new buyer.");
      return;
    }
    setBusy(true);
    setError(null);
    try {
      const { demoSignIn } = await graphql<DemoSignInData, DemoSignInVariables>(DEMO_SIGN_IN_MUTATION, {
        input: id ? { buyerId: id } : {},
      });
      saveBuyerToken(demoSignIn.token);
      onSignedIn();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not sign in.");
      setBusy(false);
    }
  }

  return (
    <Card>
      <CardHeader>
        <CardTitle className="text-xl">{title}</CardTitle>
        <CardDescription>Sandbox sign-in: enter a buyer id to reuse a wallet, or leave it blank for a new buyer.</CardDescription>
      </CardHeader>
      <form onSubmit={signIn} noValidate>
        <CardContent className="space-y-2">
          <Label htmlFor="buyer-id">Buyer id (optional)</Label>
          <Input
            id="buyer-id"
            value={buyerId}
            onChange={(event) => setBuyerId(event.target.value)}
            placeholder="00000000-0000-0000-0000-000000000000"
            autoComplete="off"
            spellCheck={false}
            className="font-mono"
            aria-invalid={error ? true : undefined}
            aria-describedby={error ? "buyer-id-error" : undefined}
          />
          {error && (
            <p id="buyer-id-error" className="text-destructive text-sm" role="alert">
              {error}
            </p>
          )}
        </CardContent>
        <CardFooter className="mt-6">
          <Button type="submit" className="w-full" disabled={busy}>
            {busy && <Loader2 className="animate-spin" />}
            {busy ? "Signing in…" : "Continue"}
          </Button>
        </CardFooter>
      </form>
    </Card>
  );
}
