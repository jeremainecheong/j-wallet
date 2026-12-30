"use client";

import { useEffect, useState } from "react";
import { AlertCircle, CheckCircle2 } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { treeRows } from "@/lib/books/tree";
import { cn } from "@/lib/utils";

type Payment = { name: string; cents: number };

const HONEST: Payment[] = [
  { name: "Ana", cents: 1250 },
  { name: "Ben", cents: 480 },
  { name: "Chloe", cents: 3600 },
  { name: "Dev", cents: 925 },
  { name: "Ella", cents: 1999 },
  { name: "Finn", cents: 640 },
  { name: "Grace", cents: 5500 },
  { name: "Hugo", cents: 315 },
];
const LATER: Payment[] = [
  { name: "Iris", cents: 780 },
  { name: "Jun", cents: 2240 },
];

const dollars = (cents: number) => `$${(cents / 100).toFixed(2)}`;
const text = ({ name, cents }: Payment) => `${name} paid ${dollars(cents)}`;
// Enough to see that two differ.
const short = (hash: string) => hash.replace(/[^a-z0-9]/gi, "").slice(0, 3).toUpperCase();

type Seen = { rows: string[][]; prefix: string };

// Eight invented payments under real hashes: the reader changes the past and sees who notices.
export function TryToCheat() {
  const [payments, setPayments] = useState(HONEST);
  const [chosen, setChosen] = useState(2);
  const [honest, setHonest] = useState<string[][] | null>(null);
  const [now, setNow] = useState<Seen | null>(null);

  useEffect(() => {
    void treeRows(HONEST.map(text)).then(setHonest);
  }, []);
  useEffect(() => {
    let current = true;
    const texts = payments.map(text);
    void Promise.all([treeRows(texts), treeRows(texts.slice(0, HONEST.length))]).then(([rows, first]) => {
      if (current) setNow({ rows, prefix: first.at(-1)![0] });
    });
    return () => {
      current = false;
    };
  }, [payments]);

  const at = Math.min(chosen, payments.length - 1);
  const one = payments[at];
  const added = payments.length - HONEST.length;
  const known = new Set(honest?.flat());
  const remembered = honest?.at(-1)?.[0];
  const caught = Boolean(now && remembered && now.prefix !== remembered);
  const width = payments.length;

  const cheat = {
    change: () => setPayments(payments.map((payment, i) => (i === at ? { ...payment, cents: payment.cents + 1 } : payment))),
    remove: () => setPayments(payments.filter((_, i) => i !== at)),
    swap: () => {
      const next = (at + 1) % payments.length;
      setPayments(payments.map((payment, i) => (i === at ? payments[next] : i === next ? payments[at] : payment)));
    },
  };

  return (
    <div className="bg-card rounded-[2rem] border p-5 md:p-10">
      <div className="grid gap-8 md:grid-cols-[minmax(0,1fr)_17rem] md:gap-12">
        <div className="min-w-0">
          <div aria-hidden className="space-y-3">
            {[...(now?.rows ?? honest ?? [])].reverse().map((row, i, all) => (
              <div key={all.length - i} className="grid gap-1" style={{ gridTemplateColumns: `repeat(${width}, minmax(0, 1fr))` }}>
                {row.map((hash, place) => {
                  const under = 2 ** (all.length - 1 - i);
                  const span = Math.min(under, width - place * under);
                  return (
                    <div key={place} className="flex justify-center" style={{ gridColumn: `span ${span}` }}>
                      <span
                        className={cn(
                          "flex h-7 w-full max-w-12 items-center justify-center rounded-md border font-mono text-[0.65rem] transition-colors duration-500 motion-reduce:transition-none",
                          honest && !known.has(hash) && "border-foreground bg-foreground text-background",
                        )}
                      >
                        {short(hash)}
                      </span>
                    </div>
                  );
                })}
              </div>
            ))}
          </div>
          <div role="group" aria-label="Payments" className="mt-3 grid gap-1" style={{ gridTemplateColumns: `repeat(${width}, minmax(0, 1fr))` }}>
            {payments.map((payment, i) => (
              <button
                key={payment.name}
                type="button"
                aria-pressed={i === at}
                aria-label={text(payment)}
                onClick={() => setChosen(i)}
                className={cn(
                  "hover:bg-muted flex min-h-16 min-w-0 flex-col items-center justify-center rounded-lg border border-transparent px-0.5 text-[0.65rem] sm:text-xs",
                  i === at && "border-foreground",
                )}
              >
                <span className="max-w-full truncate">{payment.name}</span>
                <span className="tabular font-medium">{(payment.cents / 100).toFixed(2)}</span>
              </button>
            ))}
          </div>
          <p className="text-muted-foreground mt-4 text-sm text-pretty">Each box is a seal made from the two under it. Black ones are not what they were.</p>
        </div>

        <div className="flex flex-col gap-2">
          <p className="mb-1 font-medium">{text(one)}</p>
          <Button variant="outline" onClick={cheat.change}>
            Add one cent
          </Button>
          <Button variant="outline" onClick={cheat.remove} disabled={payments.length <= HONEST.length - 2}>
            Make it disappear
          </Button>
          <Button variant="outline" onClick={cheat.swap}>
            Swap it with the next
          </Button>
          <Button variant="outline" onClick={() => setPayments([...payments, LATER.find(({ name }) => payments.every((payment) => payment.name !== name))!])} disabled={LATER.every(({ name }) => payments.some((payment) => payment.name === name))}>
            Let a new customer pay
          </Button>
          <Button variant="ghost" onClick={() => setPayments(HONEST)} disabled={payments === HONEST}>
            Put it all back
          </Button>
        </div>
      </div>

      <div className={cn("mt-8 flex gap-3 rounded-2xl p-5 transition-colors", caught ? "bg-foreground text-background" : "bg-muted")} aria-live="polite">
        {caught ? <AlertCircle className="mt-0.5 size-5 shrink-0" /> : <CheckCircle2 className="mt-0.5 size-5 shrink-0" />}
        <div className="min-w-0">
          <p className="font-medium">
            {caught ? "Ana's phone noticed." : added > 0 ? "Ana's phone is fine with that." : "Ana's phone agrees."}
          </p>
          <p className={cn("mt-1 text-sm text-pretty", !caught && "text-muted-foreground")}>
            {caught
              ? `It remembers ${short(remembered!)} at the top. These payments give ${short(now!.prefix)}. We could sign the new version as often as we like, and it would still not be the one Ana saw.`
              : added > 0
                ? "The record grew, and the eight payments it saw before are all still in there. That is the only change it accepts."
                : `When Ana paid, the phone kept one thing: ${remembered ? short(remembered) : "the seal"} at the top. Now try to change the past.`}
          </p>
        </div>
      </div>
    </div>
  );
}
