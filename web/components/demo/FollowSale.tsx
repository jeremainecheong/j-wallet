"use client";

import { useState } from "react";
import { toast } from "sonner";
import { ArrowRight, Loader2 } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { keepTour, STEPS } from "@/lib/demo/tour";
import { useEnter } from "./useEnter";

// Starts the tour: a fresh order at the shop, and its checkout opened as Ines.
export function FollowSale({ disabled }: { disabled: boolean }) {
  const { enter } = useEnter();
  const [busy, setBusy] = useState(false);

  async function start() {
    setBusy(true);
    try {
      const response = await fetch("/demo/sales", { method: "POST" });
      if (response.status === 429) {
        const { wait } = (await response.json()) as { wait: number };
        toast.message(`You have followed a few. The next one is ready in ${wait} seconds.`);
        return;
      }
      if (!response.ok) throw new Error(`the demo answered ${response.status}`);
      const { order_id } = (await response.json()) as { order_id: string };
      const tour = { orderId: order_id, paymentId: null, step: 0 };
      if (await enter("buyer", STEPS[0].at(tour))) keepTour(tour);
    } catch {
      toast.error("That did not start. Give it a moment and try again.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <Button size="xl" variant="gold" disabled={disabled || busy} onClick={() => void start()}>
      Follow one sale {busy ? <Loader2 className="animate-spin" /> : <ArrowRight />}
    </Button>
  );
}
