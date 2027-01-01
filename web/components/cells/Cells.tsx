"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import { STAGE } from "@/components/demo/Bench";
import { Play, RotateCcw } from "@/components/icons";
import { useFilm } from "@/components/move/useFilm";
import { Button } from "@/components/ui/button";
import { film as cut, isBroken, loadAt, measured, needs, phaseAt, relief, soFar, starts, visits, type Run } from "@/lib/demo/cells";
import breakRun from "@/lib/demo/cellsBreak.json";
import busyRun from "@/lib/demo/cellsBusy.json";
import { filmLength, ranAt, shownAt } from "@/lib/demo/move";
import { cn } from "@/lib/utils";
import { Stage } from "./Stage";
import { Timeline } from "./Timeline";

const BREAK = breakRun as unknown as Run;
const BUSY = busyRun as unknown as Run;
const RUNS = [
  { name: "Break a cell", run: BREAK },
  { name: "Overload a cell", run: BUSY },
];
const count = (n: number) => n.toLocaleString("en-US");
const percent = (part: number) => `${Math.round(part * 100)}%`;
const seconds = (ms: number, digits = 1) => (ms / 1000).toFixed(digits);

const NORMAL = { title: "A normal day", text: "Every shop and every wallet belongs to one of three cells. Each has its own database, and nothing is shared between them." };
const SAY: Record<string, { title: string; text: string }> = {
  before: NORMAL,
  killed: { title: "Cell A dies", text: "Its database and its services are killed without warning. Whoever needs something from it has to wait. In B and C it is a day like any other." },
  frozen: { title: "Cell A stops answering", text: "Worse than dying: it takes every request and says nothing. After five silent calls nobody waits for it any more, and one call a second finds out whether it is back." },
  "database frozen": { title: "Only its database hangs", text: "The service in front of it is up and looks well. The same rule keeps it from holding anybody else." },
  mending: { title: "Cell A is back", text: "Everybody who waited asks again with the same key as before. So they pay once, whatever became of the first try." },
  after: { title: "As if nothing had happened", text: "Afterwards every payment is in the books once, in every cell, and every balance is right." },
};

function tell(run: Run, ms: number) {
  if (run.mode === "break" || phaseAt(run, ms) === "before") return SAY[phaseAt(run, ms)];
  const moves = run.moves!;
  const [first, last] = [moves[0], moves.at(-1)!];
  const { worst, after } = relief(run);
  if (ms < first.at - first.closed) return { title: "Six times the customers", text: "All of them at the shops of cell A, whose database can hardly keep up. A short rush is no reason to move anybody, so it waits to see whether this one lasts." };
  if (ms < last.at + 300) return { title: "Shops move out", text: "Cell A picks the shops that help most for the least copying, asks the others for room, and sends them over while they sell. Nobody told it to." };
  return { title: "Room to breathe", text: `Cell A was ${percent(worst)} busy at its worst, and is about ${percent(after)} now. The same customers are still coming. When it is quiet again, the shops go home.` };
}

export function Cells() {
  const [which, setWhich] = useState(0);
  return (
    <div>
      <div className="mb-5 flex gap-2" role="group" aria-label="Which run to watch">
        {RUNS.map(({ name }, i) => (
          <Button key={name} variant={which === i ? "default" : "outline"} aria-pressed={which === i} onClick={() => setWhich(i)}>
            {name}
          </Button>
        ))}
      </div>
      <Film key={which} run={RUNS[which].run} />
    </div>
  );
}

function Film({ run }: { run: Run }) {
  const all = useMemo(() => visits(run), [run]);
  const parts = useMemo(() => cut(run), [run]);
  const from = shownAt(parts, starts(run));
  const { film, shown, playing, setPlaying, seek, done } = useFilm(from, filmLength(parts));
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
  }, [setPlaying]);

  const now = ranAt(parts, shown);
  const { title, text } = tell(run, now);
  const { paid, waiting } = soFar(all, now);
  const since = seconds(now - starts(run));
  return (
    <div ref={box} className={cn(STAGE, "max-sm:-mx-2")}>
      <div className="relative">
        <Stage run={run} parts={parts} film={film} />
        <ul className="absolute inset-x-0 top-0 grid grid-cols-3 px-2 pt-3 text-xs sm:px-5 sm:pt-5 sm:text-sm">
          {run.cells.map((cell, i) => (
            <li key={cell} className={cn("tabular flex justify-between gap-2 px-2 sm:px-4", i === 0 && isBroken(run, now) && "opacity-60")}>
              <span className="font-medium whitespace-nowrap">Cell {cell.toUpperCase()}</span>
              {run.mode === "busy" ? <span className="text-vault-muted">{percent(loadAt(run, i, now))}<span className="max-sm:hidden"> busy</span></span> : i === 0 && isBroken(run, now) && <span>broken</span>}
            </li>
          ))}
        </ul>
      </div>
      <div className="grid gap-x-10 gap-y-6 border-t border-white/12 p-5 md:grid-cols-[1fr_auto] md:p-8">
        <div className="min-h-34 md:min-h-28">
          <h2 className="font-display text-2xl leading-[1.02] md:text-[1.75rem]">{title}</h2>
          <p className="text-vault-muted mt-2 max-w-xl text-pretty">{text}</p>
        </div>
        <dl className="grid grid-cols-3 gap-6 md:gap-10">
          {[
            ["Paid", count(paid)],
            ["Waiting", count(waiting)],
            ["Lost", count(run.wrong)],
          ].map(([name, value]) => (
            <div key={name}>
              <dt className="text-vault-muted text-sm">{name}</dt>
              <dd className="font-display tabular mt-1 min-w-16 text-3xl leading-none md:text-4xl">{value}</dd>
            </div>
          ))}
        </dl>
      </div>
      <div className="px-5 pb-6 md:px-8 md:pb-8">
        <Timeline
          run={run}
          from={starts(run)}
          now={now}
          say={`${since} seconds in. ${title}.`}
          onSeek={(ms) => {
            setPlaying(false);
            seek(shownAt(parts, ms));
          }}
        />
        <Button
          variant="gold"
          className="mt-5 min-w-32"
          onClick={() => {
            if (done) seek(from);
            setPlaying(!playing);
          }}
        >
          {done ? <RotateCcw /> : playing ? null : <Play />} {done ? "Play it again" : playing ? "Pause" : "Play"}
        </Button>
      </div>
    </div>
  );
}

// What came of the two runs, in figures worked out from the recordings themselves.
export function Outcome() {
  const others = measured(BREAK).filter((visit) => needs(BREAK, visit) === "nothing");
  const affected = measured(BREAK).filter((visit) => needs(BREAK, visit) !== "nothing");
  const { worst, after } = relief(BUSY);
  const moves = BUSY.moves!;
  const facts = [
    [`${count(others.filter(({ again }) => !again).length)} of ${count(others.length)}`, "payments that needed nothing from the broken cell got their answer at the first try, while it was broken three times."],
    [`${seconds(Math.max(...affected.map(({ asked, told }) => told - asked)), 0)} s`, "was the longest wait for somebody who did need it. The cell was down for 12 seconds at a time."],
    [`${percent(worst)} to ${percent(after)}`, `is how busy the overloaded cell was, before and after ${moves.length} of its shops had left by themselves.`],
    [`${seconds(Math.max(...moves.map(({ closed }) => closed)), 2)} s`, "was the longest any of them was closed on the way. Payments waited that long, and went through."],
  ];
  return (
    <dl className="grid gap-x-10 gap-y-8 sm:grid-cols-2 lg:grid-cols-4">
      {facts.map(([figure, says]) => (
        <div key={says} className="flex flex-col-reverse justify-end border-t pt-5">
          <dt className="text-muted-foreground mt-2 text-pretty">{says}</dt>
          <dd className="font-display tabular text-4xl leading-none">{figure}</dd>
        </div>
      ))}
    </dl>
  );
}
