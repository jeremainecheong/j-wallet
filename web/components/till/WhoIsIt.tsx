"use client";

import { useEffect, useEffectEvent, useState } from "react";
import { Coin } from "@/components/brand/Coin";
import { Backspace } from "@/components/icons";
import { Button } from "@/components/ui/button";
import type { Person } from "@/lib/till/types";
import { cn } from "@/lib/utils";
import { usePlace } from "./usePlace";

const KEYS = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", "back"];
const LENGTH = 4;

// The locked till: tap your name, type your PIN, sell. A sale in progress is still there afterwards.
// pin is the one everybody has in the demo shop, so that a visitor gets past it.
export function WhoIsIt({ shop, staff, pin }: { shop: string; staff: Person[]; pin?: string }) {
  const [chosen, setChosen] = useState<Person | null>(staff.length === 1 ? staff[0] : null);
  if (chosen) return <PinPad key={chosen.id} shop={shop} person={chosen} hint={pin} onBack={staff.length > 1 ? () => setChosen(null) : undefined} />;
  return (
    <div className="view-in mx-auto w-full max-w-4xl px-4 py-10 md:py-14">
      <h1 className="font-display text-center text-[2.1rem] leading-[1.06] md:text-[2.75rem]">Who is selling?</h1>
      <ul className="mt-8 flex flex-wrap justify-center gap-3">
        {staff.map((person, i) => (
          <li key={person.id} className="stagger-in big-text:w-full w-[calc(50%-0.375rem)] sm:w-44" style={{ "--i": i } as React.CSSProperties}>
            <button
              type="button"
              onClick={() => setChosen(person)}
              className="bg-accent pressable focus-visible:ring-ring/60 flex min-h-36 w-full touch-manipulation flex-col items-center justify-center gap-3 rounded-[1.25rem] p-4 text-center outline-none select-none focus-visible:ring-[3px]"
            >
              <Coin name={person.name} className="size-14 text-xl" />
              <span className="max-w-full font-semibold break-words">{person.name}</span>
              {person.working_since && <span className="text-muted-foreground -mt-2 text-xs">Working</span>}
            </button>
          </li>
        ))}
      </ul>
    </div>
  );
}

function PinPad({ shop, person, hint, onBack }: { shop: string; person: Person; hint?: string; onBack?: () => void }) {
  const { busy, problem, forgetProblem, signIn } = usePlace(shop);
  const [pin, setPin] = useState("");

  const press = async (key: string) => {
    if (busy || key === "") return;
    forgetProblem();
    if (key === "back") return setPin(pin.slice(0, -1));
    const next = pin + key;
    setPin(next);
    if (next.length === LENGTH && !(await signIn(person.id, next))) setPin("");
  };
  // A keyboard or a number pad plugged into the tablet types here too.
  const onKey = useEffectEvent((event: KeyboardEvent) => {
    if (event.ctrlKey || event.metaKey || event.altKey) return;
    if (/^\d$/.test(event.key)) void press(event.key);
    else if (event.key === "Backspace") void press("back");
    else if (event.key === "Escape") onBack?.();
  });
  useEffect(() => {
    const listen = (event: KeyboardEvent) => onKey(event);
    window.addEventListener("keydown", listen);
    return () => window.removeEventListener("keydown", listen);
  }, []);

  return (
    <div className="view-in mx-auto flex w-full max-w-xs flex-col items-center px-4 py-8 md:py-12">
      <Coin name={person.name} className="size-16 text-2xl" />
      <h1 className="font-display mt-4 max-w-full text-center text-[2.1rem] leading-[1.06] break-words">{person.name}</h1>
      <p className="text-muted-foreground mt-1">{hint ? `In this demo, everyone’s PIN is ${hint}` : "Type your PIN"}</p>
      <div key={problem} role="img" aria-label={`${pin.length} of ${LENGTH} digits typed`} className={cn("mt-6 flex gap-4", problem && "shake")}>
        {Array.from({ length: LENGTH }, (_, i) => (
          <span key={i} className={cn("border-primary size-4 rounded-full border-2 transition-colors", i < pin.length && "bg-primary", busy && "opacity-50")} />
        ))}
      </div>
      <p role="alert" className="text-destructive mt-4 min-h-10 text-center text-sm text-pretty">
        {problem}
      </p>
      <div className="mt-2 grid w-full grid-cols-3 gap-2" aria-busy={busy}>
        {KEYS.map((key) =>
          key === "" ? (
            <span key="gap" />
          ) : (
            <Button
              key={key}
              variant={key === "back" ? "ghost" : "secondary"}
              className="tabular h-16 touch-manipulation rounded-2xl text-xl font-medium shadow-none"
              aria-label={key === "back" ? "Delete the last digit" : undefined}
              onClick={() => press(key)}
            >
              {key === "back" ? <Backspace className="size-6" /> : key}
            </Button>
          ),
        )}
      </div>
      {onBack && (
        <Button variant="ghost" className="mt-4" onClick={onBack}>
          Somebody else
        </Button>
      )}
    </div>
  );
}
