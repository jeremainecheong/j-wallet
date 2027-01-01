"use client";

import { useState } from "react";
import { Coin } from "@/components/brand/Coin";
import { Clock, Loader2 } from "@/components/icons";
import { Button } from "@/components/ui/button";
import type { Person } from "@/lib/till/types";
import { usePlace } from "./usePlace";

// Asks someone who is not clocked in whether they start work now. They may sell either way.
export function StartWork({ shop, person, children }: { shop: string; person: Person | null; children: React.ReactNode }) {
  const { busy, problem, clockIn } = usePlace(shop);
  const [later, setLater] = useState(false);
  if (!person || person.working_since || later) return children;
  return (
    <div className="view-in mx-auto flex w-full max-w-sm flex-col items-center px-4 py-12 text-center md:py-20">
      <Coin name={person.name} className="size-16 text-2xl" />
      <h1 className="font-display mt-5 text-[2.1rem] leading-[1.06] text-balance md:text-[2.75rem]">Start work now?</h1>
      <p className="text-muted-foreground mt-2 text-pretty">Your hours count from this moment, until you end work from your name at the top.</p>
      <p role="alert" className="text-destructive mt-3 min-h-5 text-sm">
        {problem}
      </p>
      <Button size="xl" className="mt-3 w-full" disabled={busy} onClick={() => clockIn()}>
        {busy ? <Loader2 className="animate-spin" /> : <Clock />} Start work
      </Button>
      <Button variant="ghost" className="mt-2 h-11 w-full" disabled={busy} onClick={() => setLater(true)}>
        Only sell for now
      </Button>
    </div>
  );
}
