"use client";

import { useEffect, useState } from "react";
import { Loader2 } from "@/components/icons";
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
import { claimText, offerText } from "@/lib/rewards";
import { RewardOutcomePanel } from "./CheckoutReward";
import { ShopPanel } from "./ShopPanel";
import { StampCard } from "./StampCard";
import { Stamping } from "./Stamping";

// On the paid screen: the shop's card, with what paying earned. A payment from the balance says so in its answer (outcome). One by card is asked
// for here, in the tab that paid; without an account it can be kept in one step.
export function PaidReward({
  orderId,
  name,
  ask = false,
  offer,
  outcome,
  email,
}: {
  orderId: string | null;
  // The shop.
  name: string;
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
  if (!known) return <ShopPanel name={name} words="See you next time." />;
  return <RewardOutcomePanel name={name} program={earned?.program ?? offer?.shop.program ?? null} outcome={known} />;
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
    <ShopPanel name={name ?? "This shop"} aria-label="Rewards" words={kept ? "It is yours." : title} line={offerText(program)} data-testid="keep-reward">
      {every && (
        <Stamping>
          <StampCard name={name} every={every} stamps={earned.stampsEarned} size="large" fresh />
        </Stamping>
      )}
      <p className="text-[1.05rem] text-pretty break-words" role="status">
        {kept ? `It is waiting under ${email.trim()}. Sign in with that address within 30 days to use it. No password needed.` : body}
      </p>
      {!kept && (
        <form
          className="order-last space-y-2"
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
              className="h-12 min-w-40 flex-1 bg-[#fff] text-[#161a17]"
            />
            <Button type="submit" size="lg" className="h-12 px-7" disabled={state === "saving"} aria-busy={state === "saving"}>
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
    </ShopPanel>
  );
}
