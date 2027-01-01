"use client";

import { AlertCircle, ArrowLeft, Check, Loader2, Lock, RefreshCw, ScanFace } from "@/components/icons";
import { useEffect, useState } from "react";
import { toast } from "sonner";
import { SignInCard } from "@/components/buyer/SignInCard";
import { IdentityBadge } from "@/components/identity/IdentityBadge";
import { ProfileForm } from "@/components/identity/ProfileForm";
import { useBuyerIdentity } from "@/components/identity/useBuyerIdentity";
import { BackLink } from "@/components/shell/BackTo";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import {
  START_IDENTITY_VERIFICATION_MUTATION,
  VERIFY_IDENTITY_FOR_TEST_MUTATION,
  type BuyerIdentity,
  type BuyerTier,
  type StartIdentityVerificationData,
  type VerifyIdentityForTestData,
} from "@/graphql/identity";
import { graphql } from "@/lib/graphql";
import {
  checkErrorMessage,
  countryName,
  describeLimits,
  TIER_LABEL,
  TIER_LIMITS,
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

  if (state.kind === "loading") {
    return (
      <Page>
        <Skeleton className="h-96 rounded-[1.75rem]" />
      </Page>
    );
  }
  if (state.kind === "signedOut") {
    return (
      <Page>
        <div className="max-w-md">
          <SignInCard plain title="Sign in to verify your identity" onSignedIn={reload} />
        </div>
      </Page>
    );
  }
  if (state.kind === "failed") {
    return (
      <Page>
        <div role="alert" className="flex flex-col items-start gap-4">
          <p className="font-display text-2xl">Your account did not load.</p>
          <p className="text-muted-foreground">{state.message}</p>
          <Button variant="outline" size="lg" onClick={reload}>
            <RefreshCw /> Try again
          </Button>
        </div>
      </Page>
    );
  }

  const { identity } = state;
  return (
    <Page badge={<IdentityBadge tier={identity.tier} />} beside={<Limits current={identity.tier} />}>
      {identity.restrictedProducts.length > 0 && (
        <Alert variant="destructive" className="mb-8">
          <Lock />
          <AlertTitle>Some features are paused on your account</AlertTitle>
          <AlertDescription>
            jwallet has paused {identity.restrictedProducts.map((p) => p.replace("_", " ")).join(" and ")}. Verifying
            does not lift this; contact support.
          </AlertDescription>
        </Alert>
      )}

      <ol className="divide-y border-y">
        <ProfileStep identity={identity} onSaved={replace} />
        <DocumentStep identity={identity} onVerified={replace} />
      </ol>
    </Page>
  );
}

// What to do on the left, and what it gives on the right.
function Page({ badge, beside, children }: { badge?: React.ReactNode; beside?: React.ReactNode; children: React.ReactNode }) {
  return (
    <div className="pt-4 md:pt-6 lg:grid lg:grid-cols-[minmax(0,1.15fr)_minmax(0,1fr)] lg:gap-x-18">
      <div className="min-w-0">
        <Button asChild variant="ghost" size="sm" className="text-muted-foreground -ml-3">
          <BackLink href="/wallet">
            <ArrowLeft /> Wallet
          </BackLink>
        </Button>
        <h1 className="font-display mt-4 text-[2.75rem] leading-[0.94] md:text-[3.5rem]">Raise your limits</h1>
        <p className="text-muted-foreground mt-4 max-w-md text-pretty">
          Two short steps, and each one raises what your wallet can hold and send. Stripe checks your ID; jwallet keeps only the result.
        </p>
        {badge && <div className="mt-5">{badge}</div>}
        <div className="mt-9">{children}</div>
      </div>
      {beside && <div className="mt-12 min-w-0 lg:sticky lg:top-24 lg:mt-14 lg:self-start">{beside}</div>}
    </div>
  );
}

function Step({ n, done, title, note, children }: { n: number; done: boolean; title: string; note: string; children: React.ReactNode }) {
  return (
    <li className="grid grid-cols-[2.75rem_minmax(0,1fr)] gap-x-4 py-7">
      <span
        className={cn(
          "grid size-11 place-items-center rounded-full text-lg font-semibold",
          done ? "bg-success text-success-foreground" : "bg-vault",
        )}
        aria-hidden
      >
        {done ? <Check className="size-5" /> : n}
      </span>
      <div className="min-w-0">
        <h2 className="flex min-h-11 items-center text-xl font-semibold tracking-tight">{title}</h2>
        <p className="text-muted-foreground max-w-md text-pretty">{note}</p>
        <div className="mt-5 space-y-4">{children}</div>
      </div>
    </li>
  );
}

function ProfileStep({ identity, onSaved }: { identity: BuyerIdentity; onSaved: (identity: BuyerIdentity) => void }) {
  const profile = identity.profile;
  const [editing, setEditing] = useState(!profile);

  return (
    <Step n={1} done={!!profile} title="Your name and country" note="Unlocks sending money to people. Use your name as it appears on your ID.">
        {!editing && profile ? (
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div>
              <div className="font-semibold" data-testid="profile-name">
                {profile.firstName} {profile.lastName}
              </div>
              <div className="text-muted-foreground">{countryName(profile.country)}</div>
            </div>
            <Button variant="outline" onClick={() => setEditing(true)}>
              Edit
            </Button>
          </div>
        ) : (
          <ProfileForm
            profile={profile}
            note={identity.tier === "VERIFIED" ? "Changing your name or country means verifying your identity again." : undefined}
            onSaved={(next) => {
              onSaved(next);
              setEditing(false);
              toast.success(profile ? "Saved" : "Saved. You can send money now.");
            }}
            onCancel={profile ? () => setEditing(false) : undefined}
          />
        )}
    </Step>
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
    <Step
      n={2}
      done={verified}
      title="Verify your identity"
      note="A photo of a government ID and a selfie, checked by Stripe. Removes the balance cap and raises your limits."
    >
        {verified ? (
          <p className="text-success font-semibold" data-testid="identity-verified">
            Your identity is verified.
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
              <p className="font-medium">We are checking your document. This usually takes a minute.</p>
            )}
            {error && (
              <Alert variant="destructive">
                <AlertCircle />
                <AlertDescription>{error}</AlertDescription>
              </Alert>
            )}
            <div className="flex flex-wrap gap-2">
              <Button size="lg" onClick={startCheck} disabled={busy || !identity.profile || check?.status === "PROCESSING"}>
                {busy ? <Loader2 className="animate-spin" /> : <ScanFace />}
                {check?.status === "REQUIRES_INPUT" ? "Try the check again" : "Check my ID"}
              </Button>
              <Button size="lg" variant="ghost" onClick={simulate} disabled={busy || !identity.profile}>
                Simulate a passed check
              </Button>
            </div>
            {!identity.profile && <p className="text-muted-foreground text-sm">Add your name and country first.</p>}
            <p className="text-muted-foreground max-w-md text-sm text-pretty">
              jwallet runs on test money, so Stripe&apos;s test page needs no real ID. You can also skip Stripe with a simulated check.
            </p>
          </>
        )}
    </Step>
  );
}

// The three levels side by side, so a step shows what it changes. Yours stands on the panel. With text at double size they
// stand under each other instead, each with its name in front.
function Limits({ current }: { current: BuyerTier }) {
  const columns = TIERS.map((tier) => ({ tier, rows: describeLimits(TIER_LIMITS[tier]) }));
  const on = (tier: BuyerTier) => tier === current && "bg-vault";
  return (
    <div data-testid="tier-ladder">
      <table className="tabular w-full table-fixed text-right text-[0.8rem] big-text:block big-text:text-[0.95rem] sm:text-[0.95rem]">
        <caption className="sr-only">What a wallet can hold and send at each level</caption>
        <thead className="big-text:hidden">
          <tr className="align-bottom">
            <td className="w-[31%]" />
            {TIERS.map((tier) => (
              <th key={tier} scope="col" className={cn("rounded-t-[1.25rem] px-2 pt-4 pb-3 font-semibold sm:px-3", on(tier))}>
                {tier === current && <span className="text-vault-muted mb-0.5 block text-xs font-medium sm:text-sm">You</span>}
                {TIER_LABEL[tier]}
              </th>
            ))}
          </tr>
        </thead>
        <tbody className="big-text:block">
          {columns[0].rows.map(({ label }, row) => (
            <tr key={label} className="*:border-t big-text:block big-text:border-t big-text:pb-4 big-text:*:border-t-0">
              <th scope="row" className="text-muted-foreground py-4 pr-2 text-left font-normal text-pretty big-text:block big-text:pb-1">
                {label}
              </th>
              {columns.map(({ tier, rows }) => (
                <td
                  key={tier}
                  data-level={TIER_LABEL[tier]}
                  className={cn(
                    "px-2 py-4 font-semibold sm:px-3 big-text:flex big-text:justify-between big-text:gap-3 big-text:rounded-[0.875rem] big-text:py-1.5 big-text:before:font-normal big-text:before:content-[attr(data-level)]",
                    on(tier),
                    rows[row].value === "Not allowed" && "text-muted-foreground font-normal",
                  )}
                >
                  {rows[row].value}
                </td>
              ))}
            </tr>
          ))}
          <tr aria-hidden className="big-text:hidden">
            <td />
            {TIERS.map((tier) => (
              <td key={tier} className={cn("h-3 rounded-b-[1.25rem]", on(tier))} />
            ))}
          </tr>
        </tbody>
      </table>
      <p className="text-muted-foreground mt-4 text-sm">Limits are per wallet, in that wallet&apos;s currency.</p>
    </div>
  );
}
