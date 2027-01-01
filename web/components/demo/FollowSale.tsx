"use client";

import { useState } from "react";
import { toast } from "sonner";
import { ArrowRight, Loader2 } from "@/components/icons";
import { keepTour, STEPS } from "@/lib/demo/tour";
import { Drawing, Page } from "./drawings";
import { Row } from "./Row";
import { useEnter } from "./useEnter";

// Starts the tour: a fresh order at the shop, and its checkout opened as Ines.
export function FollowSale() {
  const { enter, entering } = useEnter();
  const [asking, setAsking] = useState(false);
  const busy = asking || entering !== null;

  async function start() {
    setAsking(true);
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
      setAsking(false);
    }
  }

  return (
    <button type="button" disabled={busy} onClick={() => void start()} className={Row.box}>
      <Drawing className={Row.picture}>
        <Page />
      </Drawing>
      <Row.Words title="Follow one sale" text="Pay at the checkout, then see it as the shop and as the back office." />
      {busy ? <Loader2 className="size-5 animate-spin" /> : <ArrowRight className={Row.arrow} />}
    </button>
  );
}
