"use client";

import Link from "next/link";
import { usd } from "@/components/demo/LiveFeed";
import { Loader2, RotateCcw } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { caught, seconds, type Chase } from "@/lib/demo/chase";
import { Chain } from "./Chain";
import { useChase, type Why } from "./useChase";

const WHY: Record<Why, string> = {
  visitor: "You have stolen a few already. The next one is ready in under a minute.",
  everybody: "Many people are stealing right now.",
  building: "The demo is being set up, which takes a few minutes.",
  unavailable: "The live one did not answer.",
};

export function Thief({ recording }: { recording: Chase }) {
  const { chase, why, running, start } = useChase(recording);
  const over = chase !== null && chase.over && caught(chase);
  const stolen = usd(recording.amounts[0]);
  const recorded = new Date(recording.at * 1000).toLocaleDateString("en-GB", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" });
  return (
    <main className="mx-auto grid w-full max-w-6xl flex-1 grid-rows-[1fr_auto] gap-x-20 px-5 pb-4 lg:grid-cols-[23rem_minmax(0,1fr)] lg:grid-rows-1 lg:items-center lg:pb-14">
      <div className="z-10 max-lg:sticky max-lg:bottom-3 max-lg:order-2 max-lg:rounded-[1.75rem] max-lg:border max-lg:border-white/14 max-lg:bg-[oklch(0.19_0_0)] max-lg:p-5 max-lg:shadow-[0_-24px_48px_-12px_oklch(0.1_0_0)]">
        <div role="status" className="lg:min-h-[19rem]">
          <div key={over ? "over" : "ask"} className="view-in">
            <h1 className="font-display text-[1.75rem] leading-[1.06] text-balance lg:text-[3.1rem]">{over ? `Noticed in ${seconds(chase.found!.after)}.` : "Follow the stolen money"}</h1>
            <p className="text-vault-muted mt-2 min-h-24 leading-6 text-pretty lg:mt-5 lg:min-h-28 lg:text-lg lg:leading-7">
              {running ? now(chase) : over ? "Flink watches everybody’s transfers at once, and saw the same money pass through three people. The next transfer is stopped until a person has looked." : `A thief takes ${stolen} from Nora and passes it from account to account. We check every transfer, and not one of them looks wrong.`}
            </p>
          </div>
        </div>
        <Button size="xl" variant={over ? "vault" : "gold"} className="mt-4 w-full lg:mt-6" aria-disabled={running || undefined} onClick={() => !running && void start()}>
          {running && <Loader2 className="animate-spin" />}
          {over && <RotateCcw />}
          {running ? "On the run" : over ? "Steal it again" : `Steal ${stolen}`}
        </Button>
        <div className="mt-2 flex min-h-9 items-center justify-between gap-4 text-sm lg:mt-3">
          {why ? (
            <p className="text-vault-muted text-pretty">
              {WHY[why]} This is a recording from {recorded}.
            </p>
          ) : over ? (
            <Link href="/engineering#thief" className="text-vault-muted hover:text-vault-foreground inline-flex h-9 items-center underline decoration-white/30 underline-offset-4">
              How it works, and how often it does
            </Link>
          ) : (
            <p className="text-vault-muted">Real transfers between invented people.</p>
          )}
        </div>
      </div>
      <div className="flex min-w-0 flex-col justify-center max-lg:order-1 max-lg:pt-2 max-lg:pb-6">
        <Chain plan={recording} chase={chase} running={running} />
      </div>
    </main>
  );
}

function now(chase: Chase | null): string {
  if (!chase || chase.hops.length === 0) return "The thief is in Nora’s account.";
  if (chase.found) return "Flink has put the three together. The thief does not know yet.";
  const { points } = chase.hops.at(-1)!;
  return chase.hops.length < 3 ? `Our check finds nothing wrong: ${points} points, and it takes ${chase.stops_at} to be stopped.` : "Three transfers, all fine on their own. Flink is looking at them together.";
}
