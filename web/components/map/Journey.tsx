"use client";

import Link from "next/link";
import { useEffect, useMemo, useRef, useState } from "react";
import { usd } from "@/components/demo/LiveFeed";
import { STAGE } from "@/components/demo/Bench";
import { ArrowRight, ChevronLeft, ChevronRight, Loader2, Pause, Play, RotateCcw, X } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { place, type PlaceId } from "@/lib/demo/map";
import { tell, timed, type Step, type TripWire, type Way } from "@/lib/demo/trip";
import { cn } from "@/lib/utils";
import { Atlas, LEG } from "./Atlas";
import { Clockwork } from "./Clockwork";
import { useTrip, type No, type Whose } from "./useTrip";

const CHOICES: { way: Way; title: string; text: string }[] = [
  { way: "card", title: "By card", text: "The long way, through Stripe" },
  { way: "balance", title: "From the balance", text: "The short way, all in core" },
];

// Long enough to have read it.
const reading = ({ way, title, text }: Step) => (way.length - 1) * LEG + 700 + (title.length + text.length) * 19;

const calm = () => window.matchMedia("(prefers-reduced-motion: reduce)").matches;

export function Journey({ recorded }: { recorded: TripWire }) {
  const { trip, sending, heard, no, send } = useTrip(recorded);
  const steps = useMemo(() => (trip ? tell(trip.wire) : []), [trip]);
  const [way, setWay] = useState<Way>("card");
  const [at, setAt] = useState(-1);
  const [playing, setPlaying] = useState(false);
  const [chosen, setChosen] = useState<PlaceId | null>(null);
  const stage = useRef<HTMLDivElement>(null);
  const last = steps.length - 1;

  // The payment that is there when the page opens sets off by itself once it is in view, for those who do not mind things moving.
  const ready = steps.length > 0;
  useEffect(() => {
    if (!ready) return;
    const watcher = new IntersectionObserver(
      ([{ isIntersecting }]) => {
        if (!isIntersecting) return;
        watcher.disconnect();
        if (calm()) setAt((was) => (was < 0 ? Number.MAX_SAFE_INTEGER : was));
        else setPlaying(true);
      },
      { threshold: 0.3 },
    );
    watcher.observe(stage.current!);
    return () => watcher.disconnect();
  }, [ready]);

  const now = Math.min(at, last);
  useEffect(() => {
    if (!playing || sending) return;
    const timer = window.setTimeout(() => (now < last ? setAt(now + 1) : setPlaying(false)), now < 0 ? 300 : reading(steps[now]));
    return () => window.clearTimeout(timer);
  }, [playing, sending, now, last, steps]);

  const go = (to: number) => {
    setChosen(null);
    setPlaying(false);
    setAt(Math.max(0, Math.min(last, to)));
  };
  const choose = (id: PlaceId) => {
    setPlaying(false);
    setChosen((was) => (was === id ? null : id));
  };
  async function pay() {
    setPlaying(false);
    setChosen(null);
    setAt(-1);
    const sent = await send(way);
    if (!sent) return setAt(Number.MAX_SAFE_INTEGER);
    if (calm()) return setAt(0);
    setPlaying(true);
    if (window.matchMedia("(max-width: 63.99rem)").matches) stage.current?.scrollIntoView({ behavior: "smooth", block: "start" });
  }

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
                if (!sending) void pay();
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
              <Button type="submit" size="xl" className="cursor-card mt-3 w-full" aria-disabled={sending || undefined}>
                {sending ? <Loader2 className="animate-spin" /> : null}
                {sending ? "On its way" : `Pay ${usd(recorded.amount)}`}
                {sending ? null : <ArrowRight />}
              </Button>
              <p className="text-muted-foreground mt-2.5 min-h-10 text-sm" role="status">
                <Say no={no} sending={sending} heard={heard} hint={CHOICES.find((one) => one.way === way)!.text} />
              </p>
            </form>
          </div>
          <div ref={stage} className="scroll-mt-4 max-lg:mt-6 lg:contents">
            <div className={cn(STAGE, "px-2 py-4 sm:p-6 lg:col-start-2 lg:row-span-2 lg:row-start-1 lg:grid lg:min-h-[max(38rem,calc(100dvh-8rem))] lg:content-center lg:px-10 lg:py-8")}>
              <Atlas layout="wide" {...atlas} className="hidden lg:block" />
              <Atlas layout="tall" {...atlas} className="mx-auto max-w-[27rem] lg:hidden" />
            </div>
            <div className="z-10 self-end lg:col-start-1 lg:row-start-2 max-lg:bg-card max-lg:sticky max-lg:bottom-3 big-text:static max-lg:mx-auto max-lg:mt-3 max-lg:max-w-[27rem] max-lg:rounded-[1.75rem] max-lg:border max-lg:p-5 max-lg:shadow-[0_-16px_44px_-20px_#1f2e4a66] lg:border-t lg:pt-5">
              {chosen ? (
                <About id={chosen} steps={steps} close={() => setChosen(null)} />
              ) : (
                <Caption trip={trip} steps={steps} at={now} sending={sending}>
                  <div className="mt-3 flex items-center gap-1">
                    <Button variant="outline" size="icon" aria-label="Back one step" disabled={now <= 0 || sending} onClick={() => go(now - 1)}>
                      <ChevronLeft />
                    </Button>
                    <Button
                      variant="outline"
                      size="icon"
                      aria-label={playing ? "Pause" : now === last ? "Play again" : "Play"}
                      disabled={!ready || sending}
                      onClick={() => {
                        if (!playing && now === last) setAt(0);
                        setPlaying(!playing);
                      }}
                    >
                      {playing ? <Pause /> : now === last ? <RotateCcw /> : <Play />}
                    </Button>
                    <Button variant="outline" size="icon" aria-label="On one step" disabled={now >= last || sending} onClick={() => go(now + 1)}>
                      <ChevronRight />
                    </Button>
                    {trip && !sending && <p className="text-muted-foreground ml-2 text-xs text-pretty">{whose(trip.whose, trip.wire)}</p>}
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

function Caption({ trip, steps, at, sending, children }: { trip: { wire: TripWire } | null; steps: Step[]; at: number; sending: boolean; children: React.ReactNode }) {
  const step = sending ? undefined : steps[at];
  return (
    <div>
      <p className="text-muted-foreground tabular text-sm">{step ? `${at + 1} of ${steps.length}` : " "}</p>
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
          <p className="text-muted-foreground mt-0.5 text-[0.95rem] text-pretty">{sending ? "Paying. Then every part is asked what it did." : trip ? "Press any part to read what it is for." : ""}</p>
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
function Say({ no, sending, heard, hint }: { no: No | null; sending: boolean; heard: number; hint: string }) {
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
  if (sending) return heard === 0 ? "Paying" : `Heard from ${heard} ${heard === 1 ? "service" : "services"} so far`;
  if (!no || (no.until > 0 && wait !== null && wait <= 0)) return hint;
  const soon = wait === null ? "in a moment" : `in ${wait} ${wait === 1 ? "second" : "seconds"}`;
  return {
    visitor: `You have sent a few. The next one can go ${soon}.`,
    everybody: `Many people are paying right now. Yours can go ${soon}.`,
    building: "The demo is being set up, which takes a few minutes. Until then, this is a recorded payment.",
    unavailable: "That did not go through. Give it a moment and try again.",
  }[no.why];
}
