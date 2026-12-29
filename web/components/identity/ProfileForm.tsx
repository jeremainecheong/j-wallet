"use client";

import { AlertCircle, Loader2 } from "@/components/icons";
import { useState } from "react";
import { useIdempotencyKey } from "@/app/(buyer)/wallet/useIdempotencyKey";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import {
  SUBMIT_BUYER_PROFILE_MUTATION,
  type BuyerIdentity,
  type SubmitBuyerProfileData,
  type SubmitBuyerProfileVariables,
} from "@/graphql/identity";
import { graphql } from "@/lib/graphql";
import { COUNTRIES, countryName } from "@/lib/identity";

// A buyer's name and country, the first step of raising limits. Used on the limits page and, for someone who has not
// given them yet, inside Send money.
export function ProfileForm({
  profile,
  submitLabel = "Save",
  note,
  onSaved,
  onCancel,
}: {
  profile: BuyerIdentity["profile"];
  submitLabel?: string;
  note?: string;
  onSaved: (identity: BuyerIdentity) => void;
  onCancel?: () => void;
}) {
  const [firstName, setFirstName] = useState(profile?.firstName ?? "");
  const [lastName, setLastName] = useState(profile?.lastName ?? "");
  const [country, setCountry] = useState(profile?.country ?? "US");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const keys = useIdempotencyKey();

  async function save(event: React.FormEvent) {
    event.preventDefault();
    const input = { firstName: firstName.trim(), lastName: lastName.trim(), country };
    if (!input.firstName || !input.lastName) return setError("Enter your first and last name.");
    setBusy(true);
    setError(null);
    try {
      const { submitBuyerProfile: result } = await graphql<SubmitBuyerProfileData, SubmitBuyerProfileVariables>(
        SUBMIT_BUYER_PROFILE_MUTATION,
        { input: { ...input, idempotencyKey: keys.keyFor(JSON.stringify(input)) } },
      );
      const [refusal] = result.errors;
      if (refusal?.code !== "RETRY") keys.settle();
      if (refusal || !result.identity) return setError(refusal?.message ?? "That did not save.");
      onSaved(result.identity);
    } catch (err) {
      setError(`${err instanceof Error ? err.message : "Something went wrong."} You can safely try again.`);
    } finally {
      setBusy(false);
    }
  }

  return (
    <form onSubmit={save} noValidate className="grid gap-4">
      <div className="grid gap-4 sm:grid-cols-2">
        <div className="grid gap-2">
          <Label htmlFor="first-name">First name</Label>
          <Input id="first-name" value={firstName} onChange={(e) => setFirstName(e.target.value)} required maxLength={100} autoComplete="given-name" />
        </div>
        <div className="grid gap-2">
          <Label htmlFor="last-name">Last name</Label>
          <Input id="last-name" value={lastName} onChange={(e) => setLastName(e.target.value)} required maxLength={100} autoComplete="family-name" />
        </div>
      </div>
      <div className="grid gap-2">
        <Label htmlFor="country">Country of residence</Label>
        <Select value={country} onValueChange={setCountry}>
          <SelectTrigger id="country" className="w-full sm:w-72">
            <SelectValue />
          </SelectTrigger>
          <SelectContent>
            {COUNTRIES.map((code) => (
              <SelectItem key={code} value={code}>
                {countryName(code)}
              </SelectItem>
            ))}
          </SelectContent>
        </Select>
      </div>
      {note && <p className="text-muted-foreground text-sm">{note}</p>}
      {error && (
        <Alert variant="destructive">
          <AlertCircle />
          <AlertDescription>{error}</AlertDescription>
        </Alert>
      )}
      <div className="flex gap-2">
        <Button type="submit" disabled={busy}>
          {busy && <Loader2 className="animate-spin" />}
          {submitLabel}
        </Button>
        {onCancel && (
          <Button type="button" variant="ghost" disabled={busy} onClick={onCancel}>
            Cancel
          </Button>
        )}
      </div>
    </form>
  );
}
