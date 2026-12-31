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
    <div className="flex min-h-28 flex-col items-center justify-start gap-3">
      {status?.state === "building" ? (
        <Progress percent={status.percent} step={status.step} />
      ) : status?.state === "failed" ? (
        <p className="text-vault-muted text-center text-sm">
          {status.step}. {shared ? "It tries again by itself in a minute." : <StartOver className="ml-1 align-middle underline underline-offset-4" />}
        </p>
      ) : (
        <>
          <Button asChild size="xl" variant="gold" className="min-w-44">
            <Link href={startOf(ACTS[0].slug)}>
              Start <ArrowRight />
            </Link>
          </Button>
          <p className="text-vault-muted text-sm">Two minutes, nothing to fill in</p>
        </>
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
    <div className="view-in mx-auto w-full max-w-md text-center">
      <div
        role="progressbar"
        aria-label="Preparing the demo"
        aria-valuenow={percent}
        aria-valuemin={0}
        aria-valuemax={100}
        className="h-1 overflow-hidden rounded-full bg-white/12"
      >
        <div className="bg-gold h-full origin-left transition-transform duration-1000 ease-out" style={{ transform: `scaleX(${percent / 100})` }} />
      </div>
      <p className="mt-4 text-sm">
        {step} <span className="tabular text-vault-muted">{percent}%</span>
      </p>
      <p className="text-vault-muted mt-1 text-sm">Six months of customers are passing through. It takes a few minutes, once.</p>
    </div>
  );
}
