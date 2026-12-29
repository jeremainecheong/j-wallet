"use client";

import { useEffect } from "react";
import { PhoneNotifications } from "@/components/app/PhoneNotifications";
import { PushCard } from "@/components/app/PushCard";
import { keepPushFresh } from "@/lib/app/push";
import { teamPush } from "@/lib/team/push";

// In Settings.
export function TeamNotifications({ userId, hidden }: { userId: string; hidden: string[] }) {
  return <PhoneNotifications api={teamPush} who={userId} hidden={hidden} className="" />;
}

// With the orders, once there was a first sale.
export function TeamPushCard({ userId }: { userId: string }) {
  useEffect(() => void keepPushFresh(teamPush, userId).catch(() => {}), [userId]);
  return (
    <PushCard api={teamPush} who={userId} title="Hear each sale">
      A notification the moment a customer pays, wherever you are.
    </PushCard>
  );
}
