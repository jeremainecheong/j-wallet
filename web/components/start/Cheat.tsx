"use client";

import { useEffect, useState } from "react";
import { HONEST, Seals, short, text } from "@/components/books/Seals";
import { AlertCircle, CheckCircle2 } from "@/components/icons";
import { treeRows } from "@/lib/books/tree";
import { cn } from "@/lib/utils";
import { Frame } from "./Frame";

const WHICH = 2;
const CHANGED = HONEST.map((payment, i) => (i === WHICH ? { ...payment, cents: payment.cents + 1 } : payment));
// Until the change has climbed to the top.
const CLIMB = 1700;

// Eight invented payments under real seals, worked out on the visitor's own device.
export function Cheat() {
  const [honest, setHonest] = useState<string[][] | null>(null);
  const [changed, setChanged] = useState<string[][] | null>(null);
  const [stage, setStage] = useState<"before" | "climbing" | "caught">("before");

  useEffect(() => {
    void Promise.all([treeRows(HONEST.map(text)), treeRows(CHANGED.map(text))]).then(([was, is]) => {
      setHonest(was);
      setChanged(is);
    });
  }, []);
  useEffect(() => {
    if (stage !== "climbing") return;
    const timer = window.setTimeout(() => setStage("caught"), CLIMB);
    return () => window.clearTimeout(timer);
  }, [stage]);

  const cheated = stage !== "before";
  const caught = stage === "caught";
  const payments = cheated ? CHANGED : HONEST;
  const top = honest?.at(-1)?.[0];
  const now = changed?.at(-1)?.[0];
  return (
    <Frame
      act="cheat"
      ask={{ title: "Now try to cheat.", text: "Eight people have paid. Ana’s phone kept the one seal at the top. Change Chloe’s payment by a cent, and see if anybody notices." }}
      button="Add one cent"
      press={() => honest && setStage("climbing")}
      going={stage === "climbing" ? { button: "Changing the past", now: "Every seal is made from the two under it, so the change climbs." } : null}
      done={caught ? { title: "Caught by a cent.", text: "The seal at the top is no longer the one on Ana’s phone. Nobody can rewrite the past unseen, and that includes us." } : null}
      again={() => setStage("before")}
      more={{ href: "/books", text: "Check the real record" }}
    >
      <div className="bg-card text-card-foreground mx-auto w-full max-w-2xl rounded-[2rem] p-4 sm:p-10">
        <div className="min-h-[10.5rem] sm:min-h-[15rem]">
          <Seals big rows={(cheated ? changed : honest) ?? []} known={honest && new Set(honest.flat())} />
        </div>
        <ul aria-label="Payments" className="mt-2 grid grid-cols-8 gap-1 sm:mt-4">
          {payments.map(({ name, cents }, i) => (
            <li key={name} className={cn("flex min-h-14 min-w-0 flex-col items-center justify-center rounded-lg text-[0.7rem] transition-colors duration-500 sm:text-sm", i === WHICH && "bg-muted", i === WHICH && cheated && "bg-primary text-primary-foreground")}>
              <span className="max-w-full truncate">{name}</span>
              <span className="tabular font-medium">{(cents / 100).toFixed(2)}</span>
            </li>
          ))}
        </ul>
        <div className={cn("mt-4 flex items-center gap-3 rounded-2xl px-4 py-3.5 text-sm transition-colors duration-500 sm:mt-8 sm:px-5 sm:text-base", caught ? "bg-primary text-primary-foreground" : "bg-muted")}>
          {caught ? <AlertCircle className="size-5 shrink-0" /> : <CheckCircle2 className="size-5 shrink-0" />}
          <p>
            Ana’s phone remembers <strong className="font-mono font-semibold">{top ? short(top) : "…"}</strong>
            {caught && now ? (
              <>
                , and is shown <strong className="font-mono font-semibold">{short(now)}</strong>
              </>
            ) : null}
          </p>
        </div>
      </div>
    </Frame>
  );
}
