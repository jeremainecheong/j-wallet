"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { BEFORE, ending, REGIONS, waiting, type Recording, type RegionId } from "@/lib/demo/region";
import { cn } from "@/lib/utils";
import { Pulse } from "./Pulse";
import { Sea } from "./Sea";

const count = (n: number) => n.toLocaleString("en-US");
const nameOf = (id: RegionId) => REGIONS.find((region) => region.id === id)!.name;

// A recorded loss of a region at its own pace. The visitor chooses which, and each choice is a run of its own.
export function Region({ recording }: { recording: Recording }) {
  const [lost, setLost] = useState<RegionId | null>(null);
  /** Milliseconds from the loss. */
  const [ms, setMs] = useState(-BEFORE);
  const [running, setRunning] = useState(false);
  const loss = recording.losses[lost ?? "singapore"];
  const until = ending(loss);

  useEffect(() => {
    if (!running) return;
    const began = performance.now();
    let frame = requestAnimationFrame(function step(now) {
      const at = Math.min(now - began - BEFORE, until);
      setMs(at);
      if (at < until) frame = requestAnimationFrame(step);
      else setRunning(false);
    });
    return () => cancelAnimationFrame(frame);
  }, [running, until]);

  const start = (id: RegionId) => {
    setLost(id);
    setMs(-BEFORE);
    setRunning(true);
  };
  const over = lost !== null && !running;
  const noticed = loss.silence >= 1;
  const confirmed = loss.answers.filter(([, at]) => at <= ms && at > -BEFORE);
  const last = confirmed.length ? confirmed.reduce((a, b) => (b[1] > a[1] ? b : a))[2] : 0;
  const leads = lost && ms >= 0 && REGIONS[last].id === lost ? null : last;
  const day = new Date(`${recording.recorded}T00:00:00Z`).toLocaleDateString("en-GB", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" });

  const title = over ? (noticed ? `${loss.silence.toFixed(1)} s, and nothing lost` : "Nobody noticed") : "Lose a whole region";
  const text = over
    ? noticed
      ? `Nobody is told yes until two regions have it. ${nameOf(REGIONS[last].id)} took over by itself, and whoever was waiting asked again. All ${count(loss.confirmed)} payments and transfers went through, each exactly once.`
      : `Singapore leads, and still had a second region to agree with. Nobody waited longer than ${loss.longest.toFixed(1)} s, and all ${count(loss.confirmed)} payments and transfers went through, each exactly once.`
    : !lost
      ? "The books are kept in three regions at once. Pick one, and everything in it goes dark while customers are paying."
      : ms < 0
        ? "Customers are paying, twenty a second."
        : leads === null
          ? `${nameOf(lost)} is gone, and nobody can pay. The other two are finding out.`
          : lost === "singapore"
            ? `${nameOf(REGIONS[leads].id)} has taken over. Whoever was waiting is asking again.`
            : `${nameOf(lost)} is gone. Singapore goes on.`;

  return (
    <main className="mx-auto grid w-full max-w-6xl flex-1 grid-rows-[1fr_auto] gap-x-16 px-5 pb-4 lg:grid-cols-[23rem_minmax(0,1fr)] lg:grid-rows-1 lg:items-center lg:pb-10">
      <div className="z-10 max-lg:sticky max-lg:bottom-3 max-lg:order-2 max-lg:rounded-[1.75rem] max-lg:border max-lg:border-white/14 max-lg:bg-[oklch(0.19_0_0)] max-lg:p-5 max-lg:shadow-[0_-24px_48px_-12px_oklch(0.1_0_0)]">
        <div role="status" className="lg:min-h-[20.5rem]">
          <div key={over ? "over" : "ask"} className="view-in">
            <h1 className="font-display text-[1.75rem] leading-[1.06] text-balance lg:text-[3.1rem]">{title}</h1>
            <p className="text-vault-muted mt-2 leading-6 text-pretty lg:mt-5 lg:text-lg lg:leading-7">{text}</p>
          </div>
        </div>
        {running ? (
          <Button size="xl" variant="vault" className="mt-4 w-full lg:mt-6 lg:mb-13" onClick={() => { setRunning(false); setMs(until); }}>
            Skip to the end
          </Button>
        ) : (
          <div className="mt-4 grid grid-cols-2 gap-2 lg:mt-6">
            <Button size="xl" variant={over ? "vault" : "gold"} className="col-span-2" onClick={() => start("singapore")}>
              Lose Singapore
            </Button>
            {(["kuala-lumpur", "jakarta"] as const).map((id) => (
              <Button key={id} size="lg" variant="vault" aria-label={`Lose ${nameOf(id)}`} onClick={() => start(id)}>
                {nameOf(id)}
              </Button>
            ))}
          </div>
        )}
        <div className={cn("text-vault-muted mt-3 space-y-1 text-sm text-pretty", running && "max-lg:hidden")}>
          <p>Our own software at its real speed, recorded on {day}. The regions and the distances between them were simulated on one machine.</p>
          <Link href="/engineering#region" className="hover:text-vault-foreground inline-block py-1 underline decoration-white/30 underline-offset-4">
            How it works, and what it costs
          </Link>
        </div>
      </div>
      <div className="flex min-w-0 flex-col justify-center max-lg:order-1 max-lg:pb-6">
        <Sea lost={lost} leads={leads} answers={loss.answers} ms={ms} />
        <div className="mt-3 flex items-end justify-between gap-4 lg:mt-5">
          <p className="text-vault-muted text-sm">Each line is somebody who was told yes</p>
          <p className="text-vault-muted tabular text-right text-sm whitespace-nowrap">
            <span className="text-vault-foreground font-medium">{lost ? waiting(loss.answers, ms) : 0}</span> waiting
          </p>
        </div>
        <div className="mt-2">
          <Pulse answers={lost ? loss.answers : []} ms={ms} until={until} still={noticed ? `${loss.silence.toFixed(1)} s` : null} />
        </div>
      </div>
    </main>
  );
}
