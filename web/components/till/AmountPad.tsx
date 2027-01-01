"use client";

import { useEffect, useEffectEvent } from "react";
import { Backspace } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { pressKey } from "@/lib/till/cart";

const KEYS = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "00", "0", "back"];

// For whatever has no button: type the price, say what it is if you like.
export function AmountPad({
  value,
  onValue,
  note,
  onNote,
  onAdd,
  text,
}: {
  value: number;
  onValue: (value: number) => void;
  note: string;
  onNote: (note: string) => void;
  onAdd: () => void;
  text: string;
}) {
  // A keyboard or a number pad plugged into the tablet types here too.
  const onKey = useEffectEvent((event: KeyboardEvent) => {
    if (event.ctrlKey || event.metaKey || event.altKey || document.activeElement instanceof HTMLInputElement) return;
    if (/^\d$/.test(event.key)) onValue(pressKey(value, event.key));
    else if (event.key === "Backspace") onValue(pressKey(value, "back"));
  });
  useEffect(() => {
    const listen = (event: KeyboardEvent) => onKey(event);
    window.addEventListener("keydown", listen);
    return () => window.removeEventListener("keydown", listen);
  }, []);

  return (
    <div className="mx-auto w-full max-w-md space-y-4">
      <output aria-label="Amount" className="tabular big-text:text-[13vw] block py-2 text-center text-[3.5rem] leading-none font-semibold tracking-[-0.045em]">
        {text}
      </output>
      <div className="grid grid-cols-3 gap-2">
        {KEYS.map((key) => (
          <Button
            key={key}
            variant={key === "back" ? "ghost" : "secondary"}
            className="tabular h-14 touch-manipulation rounded-2xl text-xl font-medium shadow-none"
            aria-label={key === "back" ? "Delete the last digit" : undefined}
            onClick={() => onValue(pressKey(value, key))}
          >
            {key === "back" ? <Backspace className="size-6" /> : key}
          </Button>
        ))}
      </div>
      <div className="grid gap-2">
        <Label htmlFor="till-note">What is it? (optional)</Label>
        <Input id="till-note" value={note} onChange={(event) => onNote(event.target.value)} maxLength={60} autoComplete="off" placeholder="Birthday cake" className="h-11" />
      </div>
      <Button variant="outline" size="lg" className="w-full" disabled={value === 0} onClick={onAdd}>
        Add to the sale
      </Button>
    </div>
  );
}
