"use client";

import { useEffect, useState } from "react";
import { Award, Check, Loader2 } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import {
  CLAIM_REWARD_MUTATION,
  EARNED_REWARD_QUERY,
  type ClaimRewardData,
  type ClaimRewardVariables,
  type EarnedReward,
  type EarnedRewardData,
  type EarnedRewardVariables,
  type OrderReward,
  type RewardOutcome,
} from "@/graphql/rewards";
import { rememberEmail, rememberedAttempt, rememberedEmail } from "@/lib/buyerSession";
import { graphql } from "@/lib/graphql";
import { claimText } from "@/lib/rewards";
import { RewardOutcomePanel } from "./CheckoutReward";
import { StampCard } from "./StampCard";

// On the paid screen: what paying earned. A payment from the balance says so in its answer (outcome). One by card is asked
// for here, in the tab that paid; without an account it can be kept in one step.
export function PaidReward({
  orderId,
  ask = false,
  offer,
  outcome,
  email,
}: {
  orderId: string | null;
  // Paid by a signed-in buyer without a card, and without an answer that says.
  ask?: boolean;
  offer: OrderReward | null;
  outcome: RewardOutcome | null;
  // Where the receipt of someone without an account went, or empty.
  email?: string;
}) {
  const [earned, setEarned] = useState<EarnedReward | null>(null);
  const [token, setToken] = useState<string | undefined>();
  useEffect(() => {
    const attempt = orderId && !outcome ? rememberedAttempt(orderId) : null;
    if (!orderId || outcome || !(attempt || ask)) return;
    let stopped = false;
    const guestToken = attempt?.guestToken;
    // The payment stands without it, so a failed read shows nothing.
    graphql<EarnedRewardData, EarnedRewardVariables>(EARNED_REWARD_QUERY, guestToken ? { guestToken } : { orderId })
      .then(({ earnedReward }) => {
        if (stopped) return;
        setToken(guestToken);
        setEarned(earnedReward);
      })
      .catch(() => {});
    return () => {
      stopped = true;
    };
  }, [orderId, outcome, ask]);

  if (earned?.claimUntil && token) return <KeepReward earned={earned} token={token} email={email} />;
  const known = outcome ?? earned;
  return known && <RewardOutcomePanel name={earned?.merchantName ?? offer?.shop.merchantName ?? null} program={earned?.program ?? offer?.shop.program ?? null} outcome={known} />;
}

function KeepReward({ earned, token, email: receipt }: { earned: EarnedReward; token: string; email?: string }) {
  const [email, setEmail] = useState(() => receipt || rememberedEmail());
  const [state, setState] = useState<"open" | "saving" | "kept">("open");
  const [error, setError] = useState<string | null>(null);
  const { program, merchantName: name } = earned;
  const { title, body } = claimText(program, earned);
  const every = program.kind === "STAMPS" ? program.every : null;
  const kept = state === "kept";

  const keep = async () => {
    setState("saving");
    setError(null);
    const address = email.trim();
    try {
      const { claimReward } = await graphql<ClaimRewardData, ClaimRewardVariables>(CLAIM_REWARD_MUTATION, { input: { guestToken: token, email: address } });
      const problem = claimReward.errors[0];
      if (problem) {
        setError(problem.message);
        return setState("open");
      }
      // Their wallet then opens with it filled in.
      rememberEmail(address);
      setState("kept");
    } catch {
      setError("That did not go through. Check your connection and try again.");
      setState("open");
    }
  };

  return (
    <section aria-label="Rewards" className="surface rise-in mb-8 space-y-4 p-5 text-left" style={{ "--i": 9 } as React.CSSProperties} data-testid="keep-reward">
      {every && <StampCard name={name} every={every} stamps={earned.stampsEarned} />}
      <div className="flex items-start gap-2.5" role="status">
        {kept ? <Check className="mt-0.5 size-5 shrink-0" aria-hidden /> : <Award className="mt-0.5 size-5 shrink-0" aria-hidden />}
        <div className="min-w-0 text-sm text-pretty">
          <p className="font-medium">{kept ? "It is yours" : title}</p>
          <p className="text-muted-foreground mt-0.5 break-words">{kept ? `It is waiting under ${email.trim()}. Sign in with that address within 30 days to use it. No password needed.` : body}</p>
        </div>
      </div>
      {!kept && (
        <form
          className="space-y-2"
          onSubmit={(event) => {
            event.preventDefault();
            void keep();
          }}
        >
          <Label htmlFor="keep-email">Your email</Label>
          <div className="flex flex-wrap gap-2">
            <Input
              id="keep-email"
              type="email"
              inputMode="email"
              autoComplete="email"
              required
              value={email}
              disabled={state === "saving"}
              aria-invalid={error ? true : undefined}
              aria-describedby={error ? "keep-problem" : undefined}
              onChange={(event) => setEmail(event.target.value)}
              placeholder="you@example.com"
              className="h-11 min-w-40 flex-1"
            />
            <Button type="submit" size="lg" className="h-11" disabled={state === "saving"} aria-busy={state === "saving"}>
              {state === "saving" && <Loader2 className="animate-spin" />} Keep it
            </Button>
          </div>
          {error && (
            <p id="keep-problem" role="alert" className="text-destructive text-sm">
              {error}
            </p>
          )}
        </form>
      )}
    </section>
  );
}
