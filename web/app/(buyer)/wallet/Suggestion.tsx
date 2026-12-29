"use client";

import { useState } from "react";
import { offersPush, PushCard } from "@/components/app/PushCard";
import { QuickUnlockCard } from "@/components/buyer/QuickUnlock";
import { isInstalled } from "@/lib/app/platform";
import { buyerPush } from "@/lib/buyer/push";

// What the installed app could do next for its owner: notifications first, then the lock. One a visit, so saying no to
// one is not met by the other.
export function AppSuggestion({ buyerId }: { buyerId: string }) {
  const [push] = useState(() => isInstalled() && offersPush(buyerPush, buyerId));
  if (!push) return <QuickUnlockCard />;
  return (
    <PushCard api={buyerPush} who={buyerId} title="Know when money comes in">
      When someone pays you, asks you for money or refunds you. Amounts and names stay off your lock screen.
    </PushCard>
  );
}

// Beside requests that wait for someone else.
export function RequestSuggestion({ buyerId }: { buyerId: string }) {
  return (
    <PushCard api={buyerPush} who={buyerId} title="Hear when they pay">
      A notification the moment one of these is paid or declined, so you do not have to look.
    </PushCard>
  );
}
