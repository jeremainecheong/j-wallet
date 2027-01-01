"use client";

import Link from "next/link";
import { ArrowRight } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { ACTS, startOf } from "@/lib/demo/path";
import { StartOver } from "./StartOver";
import { useDemoLive } from "./useDemoLive";

// The one button. While the demo's world is still being made, how far along it is.
export function Begin() {
  const { status, shared } = useDemoLive(null, true);
  return (
    <div className="flex min-h-14 flex-col items-start gap-3">
      {status?.state === "building" ? (
        <Progress percent={status.percent} step={status.step} />
      ) : status?.state === "failed" ? (
        <p className="text-muted-foreground text-sm">
          {status.step}. {shared ? "It tries again by itself in a minute." : <StartOver className="ml-1 align-middle underline underline-offset-4" />}
        </p>
      ) : (
        <Button asChild size="xl" data-magnet className="max-sm:w-full">
          <Link href={startOf(ACTS[0].slug)}>
            Start the two-minute tour <ArrowRight />
          </Link>
        </Button>
      )}
    </div>
  );
}

/** For whoever runs a demo of their own. Strangers sharing one do not get to clear it. */
export function Clear() {
  const { status, shared } = useDemoLive(null, true);
  return status?.state === "ready" && !shared ? <StartOver /> : null;
}

function Progress({ percent, step }: { percent: number; step: string }) {
  return (
    <div className="view-in w-full max-w-md">
      <div
        role="progressbar"
        aria-label="Preparing the demo"
        aria-valuenow={percent}
        aria-valuemin={0}
        aria-valuemax={100}
        className="h-1 overflow-hidden rounded-full bg-secondary"
      >
        <div className="bg-primary h-full origin-left transition-transform duration-1000 ease-out" style={{ transform: `scaleX(${percent / 100})` }} />
      </div>
      <p className="mt-4 text-sm">
        {step} <span className="tabular text-muted-foreground">{percent}%</span>
      </p>
      <p className="text-muted-foreground mt-1 text-sm">Six months of customers are passing through. It takes a few minutes, once.</p>
    </div>
  );
}
