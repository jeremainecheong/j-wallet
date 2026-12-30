"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import { Play, RotateCcw } from "@/components/icons";
import { Button } from "@/components/ui/button";
import recording from "@/lib/demo/moveRecording.json";
import { caught, filmLength, median, payments, phaseAt, ranAt, shownAt, soFar, speedAt, stretches, type Phase, type Recording } from "@/lib/demo/move";
import { Stage } from "./Stage";
import { Waits } from "./Waits";

const run = recording as unknown as Recording;
const count = (n: number) => n.toLocaleString("en-US");
const seconds = (ms: number) => (ms / 1000).toFixed(1);
// How often the words and figures follow the picture.
const TELL_EVERY = 80;

const SAY: Record<Phase, { title: string; text: string }> = {
  selling: { title: "A normal day", text: "Customers pay the shop, and every payment is written down in the first database." },
  copying: { title: "Copying, while it sells", text: `${count(run.copy.rows)} rows cross over in ${Math.round((run.copy.to - run.copy.from) / 1000)} seconds. Nothing is locked, so nobody waits for it.` },
  following: { title: "Keeping up", text: "Each new payment now follows its copy across. Every row on both sides is compared before anything changes hands." },
  closed: { title: "The door is shut", text: "Whoever pays now waits. The copy hears the last changes, both sides count the money, and the other side opens." },
  away: { title: "Open on the other side", text: "The ones who waited were first in. The changes now flow back the other way, so there is always a way home." },
  back: { title: "Home again", text: "The same steps in the other direction. Every balance is the same on both sides." },
};

export function Move() {
  const all = useMemo(() => payments(run), []);
  const parts = useMemo(() => stretches(run), []);
  const ends = filmLength(parts);
  const film = useRef(0);
  const [shown, setShown] = useState(0);
  const [playing, setPlaying] = useState(false);
  const box = useRef<HTMLDivElement>(null);

  // Starts by itself once it is in view, for those who do not mind things moving.
  useEffect(() => {
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    const watcher = new IntersectionObserver(
      ([{ isIntersecting }]) => {
        if (!isIntersecting) return;
        setPlaying(true);
        watcher.disconnect();
      },
      { threshold: 0.4 },
    );
    watcher.observe(box.current!);
    return () => watcher.disconnect();
  }, []);

  useEffect(() => {
    if (!playing) return;
    let frame = 0;
    let before = performance.now();
    let told = 0;
    const tick = (now: number) => {
      // A tab that was away goes on where it was.
      film.current = Math.min(ends, film.current + Math.min(now - before, 100));
      before = now;
      if (now - told > TELL_EVERY || film.current === ends) {
        told = now;
        setShown(film.current);
      }
      if (film.current === ends) setPlaying(false);
      else frame = requestAnimationFrame(tick);
    };
    frame = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(frame);
  }, [playing, ends]);

  const seek = (to: number) => {
    setPlaying(false);
    film.current = Math.max(0, Math.min(ends, to));
    setShown(film.current);
  };
  const now = ranAt(parts, shown);
  const phase = phaseAt(run, now);
  const { paid, waiting } = soFar(all, now);
  const slow = speedAt(parts, shown) < 1;
  const done = shown >= ends;

  return (
    <div ref={box} className="ring-foil overflow-clip rounded-[2rem] bg-white/[0.035]">
      <div className="relative">
        <Stage run={run} all={all} parts={parts} film={film} />
        <p className="tabular text-vault-muted absolute top-4 right-5 text-sm">
          {seconds(now)} s{slow && <span className="text-vault-foreground">, slowed down 5 times</span>}
        </p>
      </div>
      <div className="grid gap-x-10 gap-y-6 border-t border-white/12 p-5 md:grid-cols-[1fr_auto] md:p-8">
        <div className="min-h-30 md:min-h-24">
          <h2 className="font-display text-2xl leading-tight md:text-[1.75rem]">{SAY[phase].title}</h2>
          <p className="text-vault-muted mt-2 max-w-xl text-pretty">{SAY[phase].text}</p>
        </div>
        <dl className="grid grid-cols-3 gap-6 md:gap-10">
          {[
            ["Answered", count(paid)],
            ["Waiting", count(waiting)],
            ["Failed", count(run.failed)],
          ].map(([name, value]) => (
            <div key={name}>
              <dt className="text-vault-muted text-sm">{name}</dt>
              <dd className="font-display tabular mt-1 min-w-16 text-3xl leading-none md:text-4xl">{value}</dd>
            </div>
          ))}
        </dl>
      </div>
      <div className="px-5 pb-6 md:px-8 md:pb-8">
        <Waits run={run} all={all} now={now} say={`${seconds(now)} seconds in. ${SAY[phase].title}.`} onSeek={(ms) => seek(shownAt(parts, ms))} />
        <div className="mt-5 flex flex-wrap gap-2">
          <Button
            variant="gold"
            className="min-w-32"
            onClick={() => {
              if (done) film.current = 0;
              setPlaying(!playing);
            }}
          >
            {done ? <RotateCcw /> : playing ? null : <Play />} {done ? "Play it again" : playing ? "Pause" : "Play"}
          </Button>
          {run.switches.map(({ to, closed }) => (
            <Button
              key={to}
              variant="vault"
              onClick={() => {
                seek(shownAt(parts, closed) - 1500);
                setPlaying(true);
              }}
            >
              {to === "second" ? "See it move over" : "See it come home"}
            </Button>
          ))}
        </div>
      </div>
    </div>
  );
}

// What came of the run, in figures worked out from the recording itself.
export function Outcome() {
  const all = payments(run);
  const stopped = caught(all, run.switches);
  const next = all.filter(({ busy }) => !busy).map(({ asked, told }) => told - asked);
  const longest = Math.max(...run.switches.map((one) => one.for));
  const facts = [
    [`${count(run.failed)} of ${count(run.requests)}`, "requests failed or had to be sent again."],
    [`${(longest / 1000).toFixed(2)} s`, "was the longest the door was shut."],
    [
      count(stopped.length),
      stopped.length === 0
        ? "payments happened to arrive at a shut door."
        : `${stopped.length === 1 ? "payment" : "payments"} met a shut door. The slowest took ${(Math.max(...stopped.map(({ asked, told }) => told - asked)) / 1000).toFixed(1)} seconds, and all went through.`,
    ],
    [`${median(next)} ms`, "is what paying took at the shop next door, half of the time. It never moved."],
  ];
  return (
    <dl className="grid gap-x-10 gap-y-8 sm:grid-cols-2 lg:grid-cols-4">
      {facts.map(([figure, says]) => (
        <div key={says} className="flex flex-col-reverse justify-end border-t border-white/12 pt-5">
          <dt className="text-vault-muted mt-2 text-pretty">{says}</dt>
          <dd className="font-display tabular text-3xl leading-none">{figure}</dd>
        </div>
      ))}
    </dl>
  );
}
