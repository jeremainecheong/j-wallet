"use client";

import { useState } from "react";
import { toast } from "sonner";
import { Clock, Loader2 } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { clock } from "@/lib/store/times";
import type { StoreSettings } from "@/lib/store/types";
import { changeQueue } from "@/lib/store/useQueue";
import { TillError, tillFetch } from "@/lib/till/browser";
import { Stepper } from "./Stepper";

const BREAKS = [15, 30, 60, 120];
const STEP = 5;
const LONGEST = 120;
const lasting = (minutes: number) => (minutes < 60 ? `${minutes} minutes` : minutes === 60 ? "1 hour" : `${minutes / 60} hours`);

// How busy it is: how long an order takes right now, and a break from new ones. Whoever stands at the counter knows best.
export function StoreControls({ shop, store, mayChange }: { shop: string; store: StoreSettings; mayChange: boolean }) {
  const [busy, setBusy] = useState(false);
  async function send(body: { pause: number } | { prep: number }) {
    setBusy(true);
    try {
      const next = await tillFetch<StoreSettings>(shop, "/store", { method: "POST", body });
      changeQueue((queue) => ({ ...queue, store: next }));
    } catch (error) {
      toast.error(error instanceof TillError ? error.message : "Something went wrong.");
    } finally {
      setBusy(false);
    }
  }
  const { paused_until, prep_minutes, published, time_zone } = store;
  if (!published) return <p className="text-muted-foreground text-sm">The store is closed to customers.</p>;
  return (
    <div className="flex flex-wrap items-center gap-x-6 gap-y-3">
      <div className="flex items-center gap-3">
        <span className="text-sm">
          <span className="block font-medium">An order takes</span>
          <span className="text-muted-foreground">minutes, right now</span>
        </span>
        {mayChange ? (
          <Stepper value={prep_minutes} min={0} max={LONGEST} what="step of 5 minutes" onChange={(value) => !busy && void send({ prep: Math.max(0, Math.min(LONGEST, prep_minutes + (value > prep_minutes ? STEP : -STEP))) })} />
        ) : (
          <span className="tabular font-semibold">{prep_minutes}</span>
        )}
      </div>
      {paused_until ? (
        <div className="flex items-center gap-3">
          <span className="text-sm">
            <span className="block font-medium">New orders are paused</span>
            <span className="text-muted-foreground tabular">until {clock(paused_until * 1000, time_zone)}</span>
          </span>
          {mayChange && (
            <Button disabled={busy} onClick={() => void send({ pause: 0 })}>
              {busy && <Loader2 className="animate-spin" />} Take orders again
            </Button>
          )}
        </div>
      ) : (
        mayChange && (
          <DropdownMenu>
            <DropdownMenuTrigger asChild>
              <Button variant="outline" disabled={busy}>
                <Clock /> Pause new orders
              </Button>
            </DropdownMenuTrigger>
            <DropdownMenuContent align="end">
              {BREAKS.map((minutes) => (
                <DropdownMenuItem key={minutes} onSelect={() => void send({ pause: minutes })}>
                  For {lasting(minutes)}
                </DropdownMenuItem>
              ))}
            </DropdownMenuContent>
          </DropdownMenu>
        )
      )}
    </div>
  );
}
