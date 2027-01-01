"use client";

import Link from "next/link";
import { useEffect, useEffectEvent, useMemo, useRef, useState } from "react";
import { usd } from "@/components/demo/LiveFeed";
import { STAGE } from "@/components/demo/Bench";
import { ArrowRight, ChevronLeft, ChevronRight, Loader2, Pause, Play, RotateCcw, X } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { place, type PlaceId } from "@/lib/demo/map";
import { certain, tell, timed, type Step, type TripWire, type Way } from "@/lib/demo/trip";
import { calm } from "@/lib/motion/calm";
import { cn } from "@/lib/utils";
import { Atlas, LEG } from "./Atlas";
import { Clockwork } from "./Clockwork";
import { useFollow } from "./useFollow";
import { useTrip, type No, type Whose } from "./useTrip";
import { useWalk } from "./useWalk";

const CHOICES: { way: Way; title: string; text: string }[] = [
  { way: "card", title: "By card", text: "The long way, through Stripe" },
  { way: "balance", title: "From the balance", text: "The short way, all in core" },
];

// Long enough to have read it.
const reading = ({ way, title, text }: Step) => (way.length - 1) * LEG + 700 + (title.length + text.length) * 19;

export function Journey({ recorded }: { recorded: TripWire }) {
  const { trip, live, late, no, send } = useTrip(recorded);
  const sending = live !== null;
  const shown = live ?? trip?.wire;
  const steps = useMemo(() => (shown ? tell(shown) : []), [shown]);
  const booked = steps.find(({ key }) => key === "booked");
  // Once the money has moved, nobody has to wait for the rest before they pay again.
  const paying = sending && !booked;
  const { at, last, walking, stand, walk } = useWalk(steps, live && certain(live, steps), reading);
  const [way, setWay] = useState<Way>("card");
  const [chosen, setChosen] = useState<PlaceId | null>(null);
  // Somebody pressed Pay or Play.
  const [asked, setAsked] = useState(false);
  const stage = useRef<HTMLDivElement>(null);

  // The payment that is there when the page opens sets off by itself once it is in view, for those who do not mind things moving.
  const ready = steps.length > 0;
  const seen = useEffectEvent(() => {
    if (sending || at >= 0) return;
    if (calm()) stand(last);
    else walk(true);
  });
  useEffect(() => {
    if (!ready) return;
    const watcher = new IntersectionObserver(
      ([{ isIntersecting }]) => {
        if (!isIntersecting) return;
        watcher.disconnect();
        seen();
      },
      { threshold: 0.3 },
    );
    watcher.observe(stage.current!);
    return () => watcher.disconnect();
  }, [ready]);

  const go = (to: number) => {
    setChosen(null);
    walk(false);
    stand(Math.max(0, to));
  };
  const choose = (id: PlaceId) => {
    walk(false);
    setChosen((was) => (was === id ? null : id));
  };
  // The map sets off with the press and lights up as the parts report.
  async function pay() {
    setChosen(null);
    setAsked(true);
    stand();
    walk(!calm());
    if (await send(way)) {
      if (calm()) stand(0);
      return;
    }
    walk(false);
    stand(last);
  }

  // On a phone the map is below the button. It comes into view once the payment was taken on, and goes along with it. The one that
  // plays by itself when the page opens leaves the page where it is.
  useFollow(stage, asked && walking && (!sending || last > 0), at);

  const now = sending && at < 0 && !walking ? last : at;

  const atlas = { steps, at: now, chosen, choose };
  return (
    <>
      <section className="mx-auto max-w-[84rem] px-3 pt-2 pb-14 sm:px-5 md:pb-20">
        <div className="lg:grid lg:grid-cols-[22.5rem_minmax(0,1fr)] lg:grid-rows-[auto_1fr] lg:gap-x-10">
          <div className="max-sm:px-2 lg:pt-6">
            <h1 className="font-display rise-in text-[2.75rem] leading-[0.9] text-balance lg:text-[3.5rem]">
              What it takes to move {usd(recorded.amount)}
            </h1>
            <form
              className="rise-in mt-6"
              style={{ "--i": 1 } as React.CSSProperties}
              onSubmit={(event) => {
                event.preventDefault();
                if (!paying) void pay();
              }}
            >
              <fieldset>
                <legend className="text-muted-foreground text-[0.95rem] text-pretty">Pay {usd(recorded.amount)} for real and follow it. Each part says itself when it had your payment.</legend>
                <div className="mt-4 bg-vault grid grid-cols-2 gap-1 rounded-full p-1 big-text:grid-cols-1 big-text:rounded-[1.1rem]">
                  {CHOICES.map(({ way: one, title }) => (
                    <label key={one} className="has-checked:bg-background has-checked:shadow-sm has-focus-visible:ring-ring/60 grid h-10 cursor-pointer place-items-center rounded-full text-sm font-medium transition-colors has-focus-visible:ring-[3px]">
                      <input type="radio" name="way" value={one} checked={way === one} onChange={() => setWay(one)} className="sr-only" />
                      {title}
                    </label>
                  ))}
                </div>
              </fieldset>
              <Button type="submit" size="xl" className="cursor-card mt-3 w-full" aria-disabled={paying || undefined}>
                {paying ? <Loader2 className="animate-spin" /> : null}
                {paying ? "On its way" : `Pay ${usd(recorded.amount)}`}
                {paying ? null : <ArrowRight />}
              </Button>
              <p className="text-muted-foreground mt-2.5 min-h-10 text-sm" role="status">
                <Say
                  no={no}
                  live={live}
                  late={late}
                  hint={booked && trip?.whose === "mine" && trip.wire.way === way ? `Paid in ${timed(booked.at + booked.took)}. The map plays it slowly enough to follow.` : CHOICES.find((one) => one.way === way)!.text}
                />
              </p>
            </form>
          </div>
          <div ref={stage} className="max-lg:mt-6 sideways:grid sideways:grid-cols-[18.5rem_minmax(0,1fr)] sideways:items-start sideways:gap-x-3 lg:contents">
            <div className={cn(STAGE, "px-2 py-4 sm:p-6 sideways:order-2 sideways:px-2 sideways:py-4 lg:col-start-2 lg:row-span-2 lg:row-start-1 lg:grid lg:min-h-[max(38rem,calc(100dvh-8rem))] lg:content-center lg:px-10 lg:py-8")}>
              <Atlas layout="wide" {...atlas} className="hidden lg:block" />
              <Atlas layout="tall" {...atlas} className="mx-auto max-w-[27rem] lg:hidden" />
            </div>
            <div className="z-10 self-end lg:col-start-1 lg:row-start-2 max-lg:bg-card max-lg:sticky max-lg:bottom-3 big-text:static max-lg:mx-auto max-lg:mt-3 max-lg:max-w-[27rem] max-lg:rounded-[1.75rem] max-lg:border max-lg:p-5 max-lg:shadow-[0_-16px_44px_-20px_#1f2e4a66] sideways:top-3 sideways:bottom-auto sideways:order-1 sideways:mx-0 sideways:mt-0 sideways:self-start sideways:p-4 sideways:shadow-none lg:border-t lg:pt-5">
              {chosen ? (
                <About id={chosen} steps={steps} close={() => setChosen(null)} />
              ) : (
                <Caption ready={ready} steps={steps} at={now} open={sending}>
                  <div className="mt-3 flex items-center gap-1">
                    <Button variant="outline" size="icon" aria-label="Back one step" disabled={now <= 0} onClick={() => go(now - 1)}>
                      <ChevronLeft />
                    </Button>
                    <Button
                      variant="outline"
                      size="icon"
                      aria-label={walking ? "Pause" : now === last ? "Play again" : "Play"}
                      disabled={!ready}
                      onClick={() => {
                        if (!walking && now === last) stand(0);
                        setAsked(true);
                        walk(!walking);
                      }}
                    >
                      {walking ? <Pause /> : now === last ? <RotateCcw /> : <Play />}
                    </Button>
                    <Button variant="outline" size="icon" aria-label="On one step" disabled={now >= last} onClick={() => go(now + 1)}>
                      <ChevronRight />
                    </Button>
                    {shown && <p className="text-muted-foreground ml-2 text-xs text-pretty">{whose(sending ? "mine" : trip!.whose, shown)}</p>}
                  </div>
                </Caption>
              )}
            </div>
          </div>
        </div>
      </section>
      <Clockwork steps={sending ? [] : steps} at={now} go={go} />
    </>
  );
}

function whose(who: Whose, { at }: TripWire): string {
  if (who === "mine") return "Your payment";
  if (who === "recorded") return `Recorded on a test machine, ${new Date(at * 1000).toLocaleDateString("en-GB", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" })}`;
  const minutes = Math.round((Date.now() / 1000 - at) / 60);
  return `Another visitor’s, ${minutes < 1 ? "just now" : minutes < 60 ? `${minutes} min ago` : `${Math.round(minutes / 60)} h ago`}`;
}

// open: more steps may still come, so nobody knows yet how many there are.
function Caption({ ready, steps, at, open, children }: { ready: boolean; steps: Step[]; at: number; open: boolean; children: React.ReactNode }) {
  const step: Step | undefined = steps[at];
  return (
    <div>
      <p className="text-muted-foreground tabular text-sm">{step ? (open ? `Step ${at + 1}` : `${at + 1} of ${steps.length}`) : " "}</p>
      <div className="min-h-[6.75rem] lg:min-h-[8rem]">
        {step ? (
          <>
            <p className="mt-0.5 flex items-baseline justify-between gap-4">
              <span className="text-lg leading-snug font-semibold text-balance">{step.title}</span>
              <span className="font-display tabular shrink-0 text-lg">{timed(step.at)}</span>
            </p>
            <p className="text-muted-foreground mt-1.5 text-[0.95rem] leading-snug text-pretty">{step.text}</p>
          </>
        ) : (
          <p className="text-muted-foreground mt-0.5 text-[0.95rem] text-pretty">{ready && !open ? "Press any part to read what it is for." : ""}</p>
        )}
      </div>
      {children}
    </div>
  );
}

// What a part is for, in place of the story.
function About({ id, steps, close }: { id: PlaceId; steps: Step[]; close: () => void }) {
  const { name, made, does, why, more, silent } = place(id);
  const visits = steps.filter(({ way }) => way.includes(id));
  return (
    <div role="region" aria-label={name}>
      <div className="flex items-start justify-between gap-3">
        <p>
          <span className="block text-lg leading-snug font-semibold">{name}</span>
          <span className="text-muted-foreground text-sm">{made}</span>
        </p>
        <Button variant="outline" size="icon" aria-label="Back to the payment" onClick={close}>
          <X />
        </Button>
      </div>
      <p className="mt-2 text-[0.95rem] leading-snug text-pretty">{does}</p>
      <p className="text-muted-foreground mt-1.5 text-[0.95rem] leading-snug text-pretty">{why}</p>
      <p className="text-muted-foreground mt-2 text-sm text-pretty">{silent ?? (visits.length === 0 ? "This payment did not come by here." : `This payment came by at ${visits.map(({ at }) => timed(at)).join(", ")}.`)}</p>
      {more && (
        <Link href={more.href} className="mt-2 inline-block text-[0.95rem] underline underline-offset-4">
          {more.text}
        </Link>
      )}
    </div>
  );
}

// One line under the button: why not, or how it is going.
function Say({ no, live, late, hint }: { no: No | null; live: TripWire | null; late: boolean; hint: string }) {
  const [wait, setWait] = useState<number | null>(null);
  const until = no?.until ?? 0;
  useEffect(() => {
    if (!until) return;
    const tick = () => setWait(Math.ceil((until - Date.now()) / 1000));
    const first = window.setTimeout(tick);
    const timer = window.setInterval(tick, 1000);
    return () => {
      window.clearTimeout(first);
      window.clearInterval(timer);
    };
  }, [until]);
  if (live) {
    if (late) return "Still on its way. The server has a lot to do just now.";
    const heard = new Set(live.spans.map(({ service }) => service)).size;
    return heard === 0 ? "Paying" : `Heard from ${heard} ${heard === 1 ? "service" : "services"} so far`;
  }
  if (!no || (no.until > 0 && wait !== null && wait <= 0)) return hint;
  const soon = wait === null ? "in a moment" : `in ${wait} ${wait === 1 ? "second" : "seconds"}`;
  return {
    visitor: `You have sent a few. The next one can go ${soon}.`,
    everybody: `Many people are paying right now. Yours can go ${soon}.`,
    building: "The demo is being set up, which takes a few minutes. Until then, this is a recorded payment.",
    unavailable: "That did not go through. Give it a moment and try again.",
  }[no.why];
}
