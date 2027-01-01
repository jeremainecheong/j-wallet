"use client";

import Link from "next/link";
import { usd } from "@/components/demo/LiveFeed";
import { Bench } from "@/components/demo/Bench";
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
    <Bench
      words={
        <>
          <div role="status" className="lg:min-h-[19rem]">
            <div key={over ? "over" : "ask"} className="view-in">
              <h1 className="font-display text-[1.75rem] leading-[1.06] text-balance lg:text-[3.1rem]">{over ? `Noticed in ${seconds(chase.found!.after)}.` : "Follow the stolen money"}</h1>
              <p className="text-muted-foreground mt-2 min-h-24 leading-6 text-pretty lg:mt-5 lg:min-h-28 lg:text-lg lg:leading-7">
                {running ? now(chase) : over ? "Flink watches everybody’s transfers at once, and saw the same money pass through three people. The next transfer is stopped until a person has looked." : `A thief takes ${stolen} from Nora and passes it from account to account. We check every transfer, and not one of them looks wrong.`}
              </p>
            </div>
          </div>
          <Button size="xl" variant={over ? "outline" : "default"} className="mt-4 w-full lg:mt-6" aria-disabled={running || undefined} onClick={() => !running && void start()}>
            {running && <Loader2 className="animate-spin" />}
            {over && <RotateCcw />}
            {running ? "On the run" : over ? "Steal it again" : `Steal ${stolen}`}
          </Button>
          <div className="text-muted-foreground mt-3 min-h-9 space-y-1 text-sm text-pretty">
            {why ? (
              <p>
                {WHY[why]} This is a recording from {recorded}.
              </p>
            ) : (
              !over && <p>Real transfers between invented people.</p>
            )}
            {over && (
              <Link href="/engineering#thief" className="hover:text-foreground inline-block py-1 underline underline-offset-4">
                How it works, and how often it does
              </Link>
            )}
          </div>
        </>
      }
    >
      <Chain plan={recording} chase={chase} running={running} />
    </Bench>
  );
}

function now(chase: Chase | null): string {
  if (!chase || chase.hops.length === 0) return "The thief is in Nora’s account.";
  if (chase.found) return "Flink has put the three together. The thief does not know yet.";
  const { points } = chase.hops.at(-1)!;
  return chase.hops.length < 3 ? `Our check finds nothing wrong: ${points} points, and it takes ${chase.stops_at} to be stopped.` : "Three transfers, all fine on their own. Flink is looking at them together.";
}
