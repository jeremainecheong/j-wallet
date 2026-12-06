"use client";

import { ArrowRight } from "@/components/icons";
import Link from "next/link";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { IdentityBadge } from "./IdentityBadge";
import { useBuyerIdentity } from "./useBuyerIdentity";

const PROMPT = {
  SUBMIT_PROFILE: "Add your name to send money to people and raise your limits.",
  VERIFY_IDENTITY: "Verify your identity to remove the balance cap and raise your limits.",
  WAIT: "We are checking your document. Your limits go up when it passes.",
} as const;

// A card on the wallet home that shows the buyer's tier and, until they are
// verified, the next step. Renders nothing while loading or when signed out.
export function VerifyCallout() {
  const { state } = useBuyerIdentity();
  if (state.kind !== "ready") return null;
  const { identity } = state;
  const prompt = identity.nextAction === "NONE" ? "Your identity is verified." : PROMPT[identity.nextAction];
  return (
    <Card data-testid="verify-callout" className="rounded-2xl border-0">
      <CardHeader>
        <CardTitle className="flex items-center gap-2 text-base">
          Account level <IdentityBadge tier={identity.tier} />
        </CardTitle>
        <CardDescription>{prompt}</CardDescription>
      </CardHeader>
      <CardContent>
        <Button asChild size="sm" variant={identity.nextAction === "NONE" ? "outline" : "default"}>
          <Link href="/wallet/verify">
            {identity.nextAction === "NONE" ? "View limits" : "Raise limits"} <ArrowRight />
          </Link>
        </Button>
      </CardContent>
    </Card>
  );
}
