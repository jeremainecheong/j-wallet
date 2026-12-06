"use client";

import { AlertCircle, ArrowLeft, Check, FlaskConical, Loader2, Lock, RefreshCw, ScanFace } from "@/components/icons";
import Link from "next/link";
import { useEffect, useState } from "react";
import { toast } from "sonner";
import { SignInCard } from "@/components/buyer/SignInCard";
import { IdentityBadge } from "@/components/identity/IdentityBadge";
import { useBuyerIdentity } from "@/components/identity/useBuyerIdentity";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Skeleton } from "@/components/ui/skeleton";
import {
  START_IDENTITY_VERIFICATION_MUTATION,
  SUBMIT_BUYER_PROFILE_MUTATION,
  VERIFY_IDENTITY_FOR_TEST_MUTATION,
  type BuyerIdentity,
  type BuyerTier,
  type StartIdentityVerificationData,
  type SubmitBuyerProfileData,
  type SubmitBuyerProfileVariables,
  type VerifyIdentityForTestData,
} from "@/graphql/identity";
import { graphql } from "@/lib/graphql";
import {
  checkErrorMessage,
  COUNTRIES,
  countryName,
  describeLimits,
  TIER_LABEL,
  TIER_LIMITS,
  TIER_SUMMARY,
  TIERS,
} from "@/lib/identity";
import { cn } from "@/lib/utils";
import { useIdempotencyKey } from "../useIdempotencyKey";

export function VerifyIdentity() {
  const { state, reload, replace } = useBuyerIdentity();
  const [polls, setPolls] = useState(0);

  // Back from Stripe's hosted page: the outcome arrives by webhook, so re-read
  // for a while (until verified, or 30 seconds) rather than show a stale state.
  const waiting = state.kind === "ready" && state.identity.tier !== "VERIFIED";
  useEffect(() => {
    if (!waiting || polls >= 15 || !new URLSearchParams(window.location.search).has("returned")) return;
    const timer = setTimeout(() => {
      setPolls((n) => n + 1);
      reload();
    }, 2000);
    return () => clearTimeout(timer);
  }, [waiting, polls, reload]);

  if (state.kind === "loading") return <Skeleton className="mx-auto h-96 max-w-4xl" />;
  if (state.kind === "signedOut") {
    return (
      <div className="mx-auto max-w-md">
        <SignInCard title="Sign in to verify your identity" onSignedIn={reload} />
      </div>
    );
  }
  if (state.kind === "failed") {
    return (
      <Alert variant="destructive" className="mx-auto max-w-md">
        <AlertTitle>Could not load your account</AlertTitle>
        <AlertDescription>
          {state.message}
          <Button variant="outline" size="sm" className="mt-3" onClick={reload}>
            <RefreshCw /> Try again
          </Button>
        </AlertDescription>
      </Alert>
    );
  }

  const { identity } = state;
  return (
    <div className="mx-auto max-w-5xl space-y-6">
      <div className="space-y-2">
        <Button asChild variant="ghost" size="sm" className="-ml-2">
          <Link href="/wallet">
            <ArrowLeft /> Wallet
          </Link>
        </Button>
        <div className="flex flex-wrap items-center gap-3">
          <h1 className="text-2xl font-semibold tracking-tight">Raise your limits</h1>
          <IdentityBadge tier={identity.tier} />
        </div>
        <p className="text-muted-foreground max-w-2xl text-sm">
          J-Wallet verifies buyers in two steps. Each step raises what your wallet can hold and send. Identity documents
          are checked by Stripe Identity; J-Wallet keeps only the result.
        </p>
      </div>

      {identity.restrictedProducts.length > 0 && (
        <Alert variant="destructive">
          <Lock />
          <AlertTitle>Some features are paused on your account</AlertTitle>
          <AlertDescription>
            J-Wallet has paused {identity.restrictedProducts.map((p) => p.replace("_", " ")).join(" and ")}. Verifying
            does not lift this; contact support.
          </AlertDescription>
        </Alert>
      )}

      <div className="grid gap-6 lg:grid-cols-[minmax(0,1fr)_22rem]">
        <div className="min-w-0 space-y-6">
          <ProfileStep identity={identity} onSaved={replace} />
          <DocumentStep identity={identity} onVerified={replace} />
        </div>
        <TierLadder current={identity.tier} />
      </div>
    </div>
  );
}

function StepTitle({ n, done, children }: { n: number; done: boolean; children: React.ReactNode }) {
  return (
    <CardTitle className="flex items-center gap-3">
      <span
        className={cn(
          "grid size-7 shrink-0 place-items-center rounded-full border text-sm",
          done ? "bg-success text-success-foreground border-transparent" : "text-muted-foreground",
        )}
        aria-hidden
      >
        {done ? <Check className="size-4" /> : n}
      </span>
      {children}
    </CardTitle>
  );
}

function ProfileStep({ identity, onSaved }: { identity: BuyerIdentity; onSaved: (identity: BuyerIdentity) => void }) {
  const profile = identity.profile;
  const [editing, setEditing] = useState(!profile);
  const [firstName, setFirstName] = useState(profile?.firstName ?? "");
  const [lastName, setLastName] = useState(profile?.lastName ?? "");
  const [country, setCountry] = useState(profile?.country ?? "US");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const keys = useIdempotencyKey();

  async function save(event: React.FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    const input = {
      firstName: firstName.trim(),
      lastName: lastName.trim(),
      country,
    };
    try {
      const { submitBuyerProfile: result } = await graphql<SubmitBuyerProfileData, SubmitBuyerProfileVariables>(
        SUBMIT_BUYER_PROFILE_MUTATION,
        {
          input: { ...input, idempotencyKey: keys.keyFor(JSON.stringify(input)) },
        },
      );
      const [refusal] = result.errors;
      if (refusal?.code !== "RETRY") keys.settle();
      if (refusal || !result.identity) return setError(refusal?.message ?? "That did not save.");
      onSaved(result.identity);
      setEditing(false);
      toast.success("Profile saved");
    } catch (err) {
      setError(`${err instanceof Error ? err.message : "Something went wrong."} You can safely try again.`);
    } finally {
      setBusy(false);
    }
  }

  return (
    <Card>
      <CardHeader>
        <StepTitle n={1} done={!!profile}>
          Your name and country
        </StepTitle>
        <CardDescription>Unlocks sending money to people. Use your name as it appears on your ID.</CardDescription>
      </CardHeader>
      <CardContent>
        {!editing && profile ? (
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div className="text-sm">
              <div className="font-medium" data-testid="profile-name">
                {profile.firstName} {profile.lastName}
              </div>
              <div className="text-muted-foreground">{countryName(profile.country)}</div>
            </div>
            <Button variant="outline" size="sm" onClick={() => setEditing(true)}>
              Edit
            </Button>
          </div>
        ) : (
          <form onSubmit={save} className="grid gap-4">
            <div className="grid gap-4 sm:grid-cols-2">
              <div className="grid gap-2">
                <Label htmlFor="first-name">First name</Label>
                <Input
                  id="first-name"
                  value={firstName}
                  onChange={(e) => setFirstName(e.target.value)}
                  required
                  maxLength={100}
                  autoComplete="given-name"
                />
              </div>
              <div className="grid gap-2">
                <Label htmlFor="last-name">Last name</Label>
                <Input
                  id="last-name"
                  value={lastName}
                  onChange={(e) => setLastName(e.target.value)}
                  required
                  maxLength={100}
                  autoComplete="family-name"
                />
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
            {identity.tier === "VERIFIED" && (
              <p className="text-muted-foreground text-sm">
                Changing your name or country means verifying your identity again.
              </p>
            )}
            {error && (
              <Alert variant="destructive">
                <AlertCircle />
                <AlertDescription>{error}</AlertDescription>
              </Alert>
            )}
            <div className="flex gap-2">
              <Button type="submit" disabled={busy}>
                {busy && <Loader2 className="animate-spin" />}
                Save
              </Button>
              {profile && (
                <Button type="button" variant="ghost" disabled={busy} onClick={() => setEditing(false)}>
                  Cancel
                </Button>
              )}
            </div>
          </form>
        )}
      </CardContent>
    </Card>
  );
}

function DocumentStep({
  identity,
  onVerified,
}: {
  identity: BuyerIdentity;
  onVerified: (identity: BuyerIdentity) => void;
}) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const keys = useIdempotencyKey();
  const verified = identity.tier === "VERIFIED";
  const check = identity.verification?.current ? identity.verification : null;
  const failure = check?.status === "REQUIRES_INPUT" ? checkErrorMessage(check.lastErrorCode) : null;

  async function startCheck() {
    setBusy(true);
    setError(null);
    try {
      const { startIdentityVerification: result } = await graphql<
        StartIdentityVerificationData,
        { input: { idempotencyKey: string } }
      >(START_IDENTITY_VERIFICATION_MUTATION, { input: { idempotencyKey: keys.keyFor("start") } });
      const [refusal] = result.errors;
      if (refusal?.code !== "RETRY") keys.settle();
      if (refusal) return setError(refusal.message);
      if (result.url) return window.location.assign(result.url);
      if (result.identity) onVerified(result.identity);
    } catch (err) {
      setError(`${err instanceof Error ? err.message : "Something went wrong."} You can safely try again.`);
    }
    setBusy(false);
  }

  async function simulate() {
    setBusy(true);
    setError(null);
    try {
      const { verifyIdentityForTest: result } = await graphql<
        VerifyIdentityForTestData,
        { input: { idempotencyKey: string } }
      >(VERIFY_IDENTITY_FOR_TEST_MUTATION, {
        input: { idempotencyKey: keys.keyFor("simulate") },
      });
      const [refusal] = result.errors;
      if (refusal?.code !== "RETRY") keys.settle();
      if (refusal || !result.identity) return setError(refusal?.message ?? "That did not go through.");
      onVerified(result.identity);
      toast.success("Identity verified");
    } catch (err) {
      setError(`${err instanceof Error ? err.message : "Something went wrong."} You can safely try again.`);
    } finally {
      setBusy(false);
    }
  }

  return (
    <Card>
      <CardHeader>
        <StepTitle n={2} done={verified}>
          Verify your identity
        </StepTitle>
        <CardDescription>
          A photo of a government ID and a selfie, checked by Stripe Identity. Removes the balance cap and raises your
          limits.
        </CardDescription>
      </CardHeader>
      <CardContent className="space-y-4">
        {verified ? (
          <p className="text-success flex items-center gap-2 text-sm font-medium" data-testid="identity-verified">
            <Check className="size-4" /> Your identity is verified.
          </p>
        ) : (
          <>
            {failure && (
              <Alert variant="destructive">
                <AlertCircle />
                <AlertTitle>Your last check did not pass</AlertTitle>
                <AlertDescription>{failure} You can try again.</AlertDescription>
              </Alert>
            )}
            {check?.status === "PROCESSING" && (
              <p className="text-muted-foreground text-sm">
                We are checking your document. This usually takes a minute.
              </p>
            )}
            <Alert>
              <FlaskConical />
              <AlertTitle>Sandbox</AlertTitle>
              <AlertDescription>
                J-Wallet runs on test money, so Stripe&apos;s test verification page needs no real ID. You can also skip
                Stripe with a simulated check.
              </AlertDescription>
            </Alert>
            {error && (
              <Alert variant="destructive">
                <AlertCircle />
                <AlertDescription>{error}</AlertDescription>
              </Alert>
            )}
            <div className="flex flex-wrap gap-2">
              <Button onClick={startCheck} disabled={busy || !identity.profile || check?.status === "PROCESSING"}>
                {busy ? <Loader2 className="animate-spin" /> : <ScanFace />}
                {check?.status === "REQUIRES_INPUT" ? "Try again with Stripe Identity" : "Verify with Stripe Identity"}
              </Button>
              <Button variant="ghost" onClick={simulate} disabled={busy || !identity.profile}>
                Simulate a passed check
              </Button>
            </div>
            {!identity.profile && <p className="text-muted-foreground text-sm">Add your name and country first.</p>}
          </>
        )}
      </CardContent>
    </Card>
  );
}

function TierLadder({ current }: { current: BuyerTier }) {
  return (
    <div className="space-y-3" data-testid="tier-ladder">
      {TIERS.map((tier) => (
        <Card key={tier} className={cn("gap-3 py-4", tier === current && "ring-primary ring-2")}>
          <CardHeader className="px-4">
            <CardTitle className="flex items-center justify-between text-sm">
              {TIER_LABEL[tier]}
              {tier === current && <span className="text-primary text-xs font-medium">You are here</span>}
            </CardTitle>
            <CardDescription className="text-xs">{TIER_SUMMARY[tier]}</CardDescription>
          </CardHeader>
          <CardContent className="px-4">
            <dl className="grid grid-cols-[1fr_auto] gap-x-3 gap-y-1 text-xs">
              {describeLimits(TIER_LIMITS[tier]).map((row) => (
                <div key={row.label} className="contents">
                  <dt className="text-muted-foreground">{row.label}</dt>
                  <dd className="tabular text-right font-medium">{row.value}</dd>
                </div>
              ))}
            </dl>
          </CardContent>
        </Card>
      ))}
      <p className="text-muted-foreground px-1 text-xs">Limits are per wallet, in that wallet&apos;s currency.</p>
    </div>
  );
}
