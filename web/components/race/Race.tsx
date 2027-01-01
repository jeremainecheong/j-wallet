"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { Bench } from "@/components/demo/Bench";
import { RotateCcw } from "@/components/icons";
import { Face } from "@/components/map/Tile";
import { Button } from "@/components/ui/button";
import { finish, writtenBy, type Race as Recording } from "@/lib/demo/race";
import { cn } from "@/lib/utils";

const count = (n: number) => n.toLocaleString("en-US");
const seconds = (ms: number) => `${(ms / 1000).toFixed(1)} s`;

// A recorded run at its own pace: nothing is sped up or slowed down, so the wait for the second one is the point.
export function Race({ recording }: { recording: Recording }) {
  const { payments, database, engine } = recording;
  const [slow, quick] = [finish(database, payments), finish(engine, payments)];
  /** Milliseconds into the race, or null before it. */
  const [ms, setMs] = useState<number | null>(null);
  const [running, setRunning] = useState(false);

  useEffect(() => {
    if (!running) return;
    const began = performance.now();
    let frame = requestAnimationFrame(function step(now) {
      const at = Math.min(now - began, slow);
      setMs(at);
      if (at < slow) frame = requestAnimationFrame(step);
      else setRunning(false);
    });
    return () => cancelAnimationFrame(frame);
  }, [running, slow]);

  const over = ms !== null && ms >= slow;
  const at = ms ?? 0;
  const day = new Date(`${recording.recorded}T00:00:00Z`).toLocaleDateString("en-GB", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" });
  return (
    <Bench
      className="gap-6 lg:gap-12"
      words={
        <>
          <div role="status" className="lg:min-h-[16.5rem]">
            <div key={over ? "over" : "ask"} className="view-in">
              <h1 className="font-display text-[1.75rem] leading-[1.06] text-balance lg:text-[3.1rem]">{over ? `${Math.round(slow / quick)} times as quick` : "Race two ledgers"}</h1>
              <p className="text-muted-foreground mt-2 leading-6 text-pretty lg:mt-5 lg:min-h-36 lg:text-lg lg:leading-7">
                {over
                  ? "At writing down who paid whom, and nothing else. A whole payment also has an order, a fraud check and more, so jwallet itself would not become that much faster."
                  : running && at >= quick
                    ? `Ours has all ${count(payments)} on disk, twice. The database is still writing.`
                    : `Each writes down ${count(payments)} payments, and one counts only when it is safe on disk. One is the database we use. The other we built ourselves, and it waits until a second copy has it too.`}
              </p>
            </div>
          </div>
          {running ? (
            <Button size="xl" variant="outline" className="mt-4 w-full lg:mt-6" onClick={() => { setRunning(false); setMs(slow); }}>
              Skip to the end
            </Button>
          ) : (
            <Button size="xl" variant={over ? "outline" : "default"} className="mt-4 w-full lg:mt-6" onClick={() => { setMs(0); setRunning(true); }}>
              {over && <RotateCcw />}
              {over ? "Race again" : "Start the race"}
            </Button>
          )}
          <div className={cn("text-muted-foreground mt-3 space-y-1 text-sm text-pretty", running && "max-lg:hidden")}>
            <p>Real runs at their real speed, recorded on {day}, one after the other on the same test machine. The second copy of ours ran there too.</p>
            <Link href="/engineering#ledger" className="hover:text-foreground inline-block py-1 underline underline-offset-4">
              How ours works, and why we do not use it yet
            </Link>
          </div>
        </>
      }
    >
      <Track name="CockroachDB" made="The database we use" face="database" written={writtenBy(database, at, payments)} payments={payments} at={Math.min(at, slow)} done={at >= slow} />
      <Track name="Our own ledger" made="A program in Python" face="recon" written={writtenBy(engine, at, payments)} payments={payments} at={Math.min(at, quick)} done={at >= quick} />
    </Bench>
  );
}

const [ACROSS, DOWN] = [100, 25];

// Each dot is as many payments as it takes to fill the field.
function Track({ name, made, face, written, payments, at, done }: { name: string; made: string; face: "database" | "recon"; written: number; payments: number; at: number; done: boolean }) {
  const dots = Math.floor((written / payments) * ACROSS * DOWN);
  const rows = Math.floor(dots / ACROSS);
  const id = `dots-${face}`;
  return (
    <section aria-label={name}>
      <div className="flex items-end justify-between gap-4">
        <div className="flex items-center gap-3">
          <span className={cn("grid size-11 shrink-0 place-items-center rounded-[28%] border transition-colors duration-300 lg:size-14", done ? "border-gold bg-gold text-gold-foreground" : "border-white/16 bg-[#2a3b5b]")}>
            <Face id={face} className="size-1/2" />
          </span>
          <p className="leading-tight">
            <span className="block font-medium lg:text-lg">{name}</span>
            <span className="text-vault-muted text-sm">{made}</span>
          </p>
        </div>
        <p className="shrink-0 text-right leading-tight">
          <span className="font-display tabular block text-[1.6rem] leading-none lg:text-[2.25rem]">{count(written)}</span>
          <span className="text-vault-muted tabular text-sm">{done ? `Done in ${seconds(at)}` : seconds(at)}</span>
        </p>
      </div>
      <svg viewBox={`0 0 ${ACROSS} ${DOWN}`} aria-hidden className="mt-3 w-full lg:mt-4">
        <defs>
          <pattern id={id} width="1" height="1" patternUnits="userSpaceOnUse">
            <circle cx="0.5" cy="0.5" r="0.3" fill="var(--gold)" />
          </pattern>
        </defs>
        <rect width={ACROSS} height={DOWN} fill={`url(#${id})`} opacity="0.13" />
        <path d={`M0 0H${ACROSS}V${rows}H${dots % ACROSS}V${rows + (dots % ACROSS > 0 ? 1 : 0)}H0Z`} fill={`url(#${id})`} />
      </svg>
    </section>
  );
}
