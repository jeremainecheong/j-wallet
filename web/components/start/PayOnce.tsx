"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import { usd } from "@/components/demo/LiveFeed";
import { Atlas, LEG } from "@/components/map/Atlas";
import { useTrip } from "@/components/map/useTrip";
import { useWalk } from "@/components/map/useWalk";
import { certain, tell, timed, type Step, type TripWire } from "@/lib/demo/trip";
import { calm } from "@/lib/motion/calm";
import { Frame, type Told } from "./Frame";

// Long enough to read its title.
const looking = ({ way, title }: Step) => (way.length - 1) * LEG + 250 + title.length * 18;

// One payment across the map. It sets off the moment Pay is pressed, and the page says "Paid" as soon as the money has moved:
// what follows is watched, not waited for. When somebody has to wait for their turn, an earlier or a recorded one is shown
// instead, and the page says so.
export function PayOnce({ recorded }: { recorded: TripWire }) {
  const { trip, live, late, no, send } = useTrip(recorded);
  const [pressed, setPressed] = useState(false);
  const shown = live ?? trip?.wire ?? recorded;
  const steps = useMemo(() => tell(shown), [shown]);
  const { at, last, walking, stand, walk } = useWalk(steps, live && certain(live, steps), looking);
  const failed = no?.why === "unavailable";
  const on = pressed && !failed;
  const paid = on && steps.some(({ key }) => key === "booked");
  // For those who do not want things moving, the map lights up as the parts report.
  const now = !on ? -1 : walking ? at : last;
  const box = useRef<HTMLDivElement>(null);

  // On a phone the map is taller than the screen, so it moves along with the payment.
  const follow = on && walking;
  useEffect(() => {
    if (!follow || at < 0 || !window.matchMedia("(max-width: 63.99rem)").matches) return;
    const tiles = box.current!.querySelectorAll<HTMLElement>(".lg\\:hidden [data-state=now]");
    const ys = [...tiles].map((tile) => tile.getBoundingClientRect()).map(({ top, bottom }) => (top + bottom) / 2);
    if (ys.length > 0) window.scrollBy({ top: (Math.min(...ys) + Math.max(...ys)) / 2 - window.innerHeight * 0.32, behavior: "smooth" });
  }, [follow, at]);

  const atlas = { steps, at: now, chosen: null };
  return (
    <Frame
      act="pay"
      ask={
        failed
          ? { title: "The server needs a moment.", text: "It did not take your payment on in time, so we stopped waiting. Try once more, or skip this one." }
          : { title: "Buy a packet of seeds.", text: "You are Ines, and it costs $4.50. Press Pay, and see everything your payment sets in motion." }
      }
      button={failed ? "Try again" : `Pay ${usd(recorded.amount)}`}
      press={() => {
        setPressed(true);
        stand();
        walk(!calm());
        void send("card");
      }}
      going={on && !paid ? { button: "Paying", now: <p>{late ? "Still paying. The server has a lot to do just now." : "Paying. Every part says itself when it has your payment."}</p> } : null}
      done={paid ? told(steps, { step: walking ? steps[at] : undefined, open: live !== null, mine: live !== null || trip?.whose === "mine" }) : null}
      again={() => {
        setPressed(false);
        walk(false);
        stand();
      }}
      more={{ href: "/engineering", text: "What is each part for?" }}
    >
      <div ref={box}>
        <Atlas layout="wide" {...atlas} className="hidden lg:block" />
        <Atlas layout="tall" {...atlas} className="mx-auto max-w-[27rem] lg:hidden" />
      </div>
    </Frame>
  );
}

// step: where the map is, while it still plays. Only for the eye, or a screen reader would say all of it again at every step.
function told(steps: Step[], { step, open, mine }: { step?: Step; open: boolean; mine: boolean }): Told {
  const paid = steps.find(({ key }) => key === "booked")!;
  // That it is paid is known a moment before core has said how long it took.
  const title = open && paid.took === 0 ? "Paid." : `Paid in ${timed(paid.at + paid.took)}.`;
  const whose = mine ? "" : "Yours has to wait a moment, so this was an earlier one. ";
  if (step)
    return {
      title,
      text: (
        <>
          {whose}The map plays it slowly enough to follow.
          <span aria-hidden key={step.key} className="view-in mt-2 flex items-baseline justify-between gap-4">
            <span className="text-foreground font-medium">{step.title}</span>
            <span className="tabular shrink-0">{timed(step.at)}</span>
          </span>
        </>
      ),
    };
  if (open) return { title, text: "The shop, the books and your receipt follow by themselves." };
  const all = timed(Math.max(...steps.map(({ at, took }) => at + took)));
  const rest = ["told", "sealed", "receipt"].every((key) => steps.some((one) => one.key === key));
  return { title, text: whose + (rest ? `The shop was told, the books were sealed and a receipt was written, all within ${all}.` : `Everything else followed by itself, within ${all}.`) };
}
