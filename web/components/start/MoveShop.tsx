"use client";

import { useState } from "react";
import { run, SAY } from "@/components/move/Move";
import { Stage } from "@/components/move/Stage";
import { useFilm } from "@/components/move/useFilm";
import { caught, payments, phaseAt, ranAt, shownAt, soFar, stretches } from "@/lib/demo/move";
import { Frame } from "./Frame";

const all = payments(run);
const parts = stretches(run);
const [over] = run.switches;
// From just before the copying to a moment after the shop has opened on the other side.
const FROM = shownAt(parts, run.copy.from) - 700;
const TO = shownAt(parts, over.closed + over.for) + 3800;
const met = caught(all, run.switches);
const slowest = Math.max(...met.map(({ asked, told }) => told - asked)) / 1000;
const count = (n: number) => n.toLocaleString("en-US");
const recorded = new Date(`${run.recorded}T00:00:00Z`).toLocaleDateString("en-GB", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" });

// The first half of a recorded move: there, but not back again.
export function MoveShop() {
  const { film, shown, setPlaying, seek, done } = useFilm(FROM, TO);
  const [pressed, setPressed] = useState(false);
  const now = ranAt(parts, shown);
  const { paid, waiting } = soFar(all, now);
  const phase = SAY[phaseAt(run, now)];
  return (
    <Frame
      act="move"
      ask={{ title: "Now move the shop.", text: "All 20,000 of its sales go to another database while customers pay. Each dot is a payment." }}
      button="Move it"
      press={() => {
        setPressed(true);
        if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) seek(TO);
        else setPlaying(true);
      }}
      going={
        pressed && !done
          ? {
              button: "Skip to the end",
              now: (
                <>
                  <span className="text-foreground font-medium">{phase.title}.</span> {phase.text}
                </>
              ),
              hurry: () => {
                setPlaying(false);
                seek(TO);
              },
            }
          : null
      }
      done={
        pressed && done
          ? {
              title: `${run.failed} of ${count(run.requests)} failed.`,
              text: `There and back again. ${met.length} payments met a shut door, waited ${slowest.toFixed(1)} seconds at most, and went through.`,
            }
          : null
      }
      again={() => {
        setPressed(false);
        seek(FROM);
      }}
      more={{ href: "/demo/move", text: "See it come home" }}
    >
      <figure className="-m-4 flex flex-1 flex-col sm:-m-8">
        <Stage run={run} all={all} parts={parts} film={film} className="h-[19rem] sm:h-[32rem] sideways:h-[17rem] lg:h-auto lg:min-h-[28rem] lg:flex-1" />
        <figcaption className="flex flex-wrap items-baseline justify-between gap-x-6 gap-y-1 border-t border-white/12 px-5 py-4 text-sm sm:px-7">
          <span className="tabular">
            {count(paid)} paid, {waiting} waiting, {run.failed} failed
          </span>
          <span className="text-vault-muted">Replay of a real run, {recorded}</span>
        </figcaption>
      </figure>
    </Frame>
  );
}
