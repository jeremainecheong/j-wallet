"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import { usd } from "@/components/demo/LiveFeed";
import { Atlas, LEG } from "@/components/map/Atlas";
import { useTrip } from "@/components/map/useTrip";
import { tell, timed, type Step, type TripWire } from "@/lib/demo/trip";
import { Frame, type Told } from "./Frame";

// Long enough to read its title.
const looking = ({ way, title }: Step) => (way.length - 1) * LEG + 250 + title.length * 18;
const calm = () => window.matchMedia("(prefers-reduced-motion: reduce)").matches;

// One payment across the map. When none can be sent just now, the latest one or a recorded one is shown, and the page says so.
export function PayOnce({ recorded }: { recorded: TripWire }) {
  const { trip, sending, send } = useTrip(recorded);
  const [stage, setStage] = useState<"before" | "going" | "done">("before");
  const [at, setAt] = useState(-1);
  const shown = trip?.wire ?? recorded;
  const steps = useMemo(() => tell(shown), [shown]);
  const last = steps.length - 1;
  const box = useRef<HTMLDivElement>(null);
  const walking = stage === "going" && !sending;

  useEffect(() => {
    if (!walking) return;
    const timer = window.setTimeout(() => (at < last ? setAt(at + 1) : setStage("done")), at < 0 ? 200 : looking(steps[at]));
    return () => window.clearTimeout(timer);
  }, [walking, at, last, steps]);

  // On a phone the map is taller than the screen, so it moves along with the payment.
  useEffect(() => {
    if (!walking || at < 0 || !window.matchMedia("(max-width: 63.99rem)").matches) return;
    const tiles = box.current!.querySelectorAll<HTMLElement>(".lg\\:hidden [data-state=now]");
    const ys = [...tiles].map((tile) => tile.getBoundingClientRect()).map(({ top, bottom }) => (top + bottom) / 2);
    if (ys.length > 0) window.scrollBy({ top: (Math.min(...ys) + Math.max(...ys)) / 2 - window.innerHeight * 0.32, behavior: "smooth" });
  }, [walking, at]);

  async function press() {
    setAt(-1);
    setStage("going");
    await send("card");
    if (calm()) end();
  }
  function end() {
    setAt(last);
    setStage("done");
  }

  const step = walking ? steps[at] : undefined;
  const atlas = { steps, at: stage === "before" ? -1 : Math.min(at, last), chosen: null };
  return (
    <Frame
      act="pay"
      ask={{ title: "Buy a packet of seeds.", text: "You are Ines, and it costs $4.50. Press Pay, and see everything your payment sets in motion." }}
      button={`Pay ${usd(recorded.amount)}`}
      press={() => void press()}
      going={
        stage === "going"
          ? {
              button: sending ? "Paying" : "Skip to the end",
              now: step ? (
                <p className="flex items-baseline justify-between gap-4">
                  <span className="text-vault-foreground font-medium">{step.title}</span>
                  <span className="tabular shrink-0">{timed(step.at)}</span>
                </p>
              ) : (
                <p>Paying. Every part then says when it had your payment.</p>
              ),
              hurry: sending ? undefined : end,
            }
          : null
      }
      done={stage === "done" ? told(steps, trip?.whose === "mine") : null}
      again={() => {
        setStage("before");
        setAt(-1);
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

function told(steps: Step[], mine: boolean): Told {
  const paid = steps.find(({ key }) => key === "booked");
  const all = Math.max(...steps.map(({ at, took }) => at + took));
  const took = paid ? timed(paid.at + paid.took) : timed(all);
  const rest = ["told", "sealed", "receipt"].every((key) => steps.some((step) => step.key === key));
  const text = rest ? `The shop was told, the books were sealed and a receipt was written, all within ${timed(all)}.` : `Everything else followed by itself, within ${timed(all)}.`;
  return mine ? { title: `Paid in ${took}.`, text } : { title: `Paid in ${took}.`, text: `Yours has to wait a moment, so this was an earlier one. ${text}` };
}
