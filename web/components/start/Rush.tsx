"use client";

import { useState } from "react";
import { usd } from "@/components/demo/LiveFeed";
import { NAMES } from "@/components/engine/Engine";
import { Ring } from "@/components/engine/Ring";
import { useBursts } from "@/components/engine/useBursts";
import { over, right, type Burst } from "@/lib/demo/burst";
import { Frame, type Told } from "./Frame";

const SIZE = 500;

// Five hundred payments between twelve people. When the server has had enough, the latest burst stands in, and the page says whose it was.
export function Rush() {
  const { hall, burst, no, mine, fire } = useBursts();
  const [stage, setStage] = useState<"before" | "fired" | "refused">("before");
  // The one that was watched to its end. Somebody else's next one does not take its place.
  const [kept, setKept] = useState<Burst | null>(null);
  const total = hall?.total ?? 1200_00;

  const pressed = stage !== "before";
  const own = (one: Burst | null) => one !== null && one.id === mine;
  const shown = pressed ? (kept ?? (stage === "refused" || own(burst) ? burst : null)) : null;
  if (shown && !kept && over(shown)) setKept(shown);
  const done = kept ? told(kept, own(kept), total) : null;
  const failed = pressed && !done && (no?.why === "unavailable" || (stage === "refused" && !burst));

  return (
    <Frame
      act="rush"
      ask={
        failed
          ? { title: "The server needs a moment.", text: "It does not answer right now, so we stopped waiting. Try once more, or skip this one." }
          : { title: "Now 500 at once.", text: `Twelve people have ${usd(total)} between them. Let them all pay each other at the same time, and lose one answer in four on the way.` }
      }
      button={failed ? "Try again" : `Fire ${SIZE} payments`}
      press={() => {
        setKept(null);
        setStage("fired");
        void fire(SIZE, "lost").then((fired) => fired || setStage("refused"));
      }}
      going={
        pressed && !done && !failed
          ? {
              button: "Payments are running",
              now: (
                <>
                  <span className="text-foreground tabular">{shown?.figures.paid ?? 0}</span> of {shown?.size ?? SIZE} paid. Watch the total in the middle: it must not move.
                </>
              ),
            }
          : null
      }
      done={done}
      again={() => {
        setKept(null);
        setStage("before");
      }}
      more={{ href: "/demo/engine", text: "Try it harder" }}
    >
      <div className="max-sm:-mx-2">
        <Ring names={hall?.people ?? NAMES} burst={shown} total={total} />
      </div>
    </Frame>
  );
}

function told(burst: Burst, own: boolean, total: number): Told {
  const { paid, declined, repeats } = burst.figures;
  const unsent = burst.size - paid - declined;
  if (burst.state === "failed") return { title: "That one broke off.", text: "Nothing is lost: a payment is saved whole or not at all. Try another." };
  if (!right(burst)) return { title: "That is not right.", text: "Not every check on the database came out as it should. The full page says which." };
  const whose = own ? "" : "The server is busy, so this is the latest one somebody else fired. ";
  const twice = repeats > 0 ? `${repeats} had to be sent again, and nobody paid twice. ` : "";
  const short = declined > 0 ? `${declined} had too little left and were turned away. ` : "";
  const late = unsent > 0 ? `The last ${unsent} ran out of time and were never sent. ` : "";
  return { title: `${paid} paid. Still ${usd(total)}.`, text: `${whose}${twice}${short}${late}It took ${(burst.elapsed / 1000).toFixed(1)} seconds, and then the database was counted, line by line.` };
}
