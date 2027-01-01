"use client";

import Link from "next/link";
import { useRef, useState } from "react";
import { AlertCircle, CheckCircle2, Loader2, ShieldCheck } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogTitle } from "@/components/ui/dialog";
import { checkPayment, type Checked } from "@/lib/books/check";
import { type Failure, ProofError, type SealedReceipt } from "@/lib/books/proof";
import { lastSeen } from "@/lib/books/record";
import { saveFile } from "@/lib/books/save";
import { count, FAILED, historyWords, line } from "@/lib/books/words";

// Sealing takes a second or two after a payment, so a reader who is quicker waits here.
const TRIES = 6;
const PAUSE_MS = 1_500;

type State = { at: "checking" } | { at: "waiting" } | { at: "unreachable" } | { at: "failed"; failure: Failure } | { at: "good"; checked: Checked };

// Checks one payment on the reader's own device. load gives the receipt, null while it is not sealed yet.
export function CheckPayment({ load, className, size = "lg" }: { load: () => Promise<SealedReceipt | null>; className?: string; size?: "sm" | "lg" }) {
  const [open, setOpen] = useState(false);
  const [state, setState] = useState<State>({ at: "checking" });
  const [receipt, setReceipt] = useState<SealedReceipt | null>(null);
  const run = useRef(0);

  async function check() {
    const mine = ++run.current;
    const show = (next: State) => {
      if (run.current === mine) setState(next);
    };
    show({ at: "checking" });
    try {
      let found = await load();
      for (let tries = 1; !found && tries < TRIES && run.current === mine; tries++) {
        await new Promise((done) => setTimeout(done, PAUSE_MS));
        found = await load();
      }
      if (run.current !== mine) return;
      setReceipt(found);
      show(found ? { at: "good", checked: await checkPayment(found) } : { at: "waiting" });
    } catch (error) {
      show(error instanceof ProofError ? { at: "failed", failure: error.failure } : { at: "unreachable" });
    }
  }

  function change(next: boolean) {
    setOpen(next);
    if (next) void check();
    else run.current++;
  }

  return (
    <>
      <Button variant="outline" size={size} className={className} onClick={() => change(true)}>
        <ShieldCheck /> Check this payment
      </Button>
      <Dialog open={open} onOpenChange={change}>
        <DialogContent className="sm:max-w-md">
          <Result state={state} />
          <div className="mt-2 grid gap-2">
            {receipt && (state.at === "good" || state.at === "failed") && (
              <Button size="lg" onClick={() => saveFile("jwallet-receipt.json", receipt)}>
                Save the proof
              </Button>
            )}
            {state.at === "failed" && state.failure === "history" && (
              <Button size="lg" variant="outline" onClick={() => saveFile("jwallet-seen.json", lastSeen())}>
                Save what this device remembers
              </Button>
            )}
            {(state.at === "waiting" || state.at === "unreachable") && (
              <Button size="lg" onClick={() => void check()}>
                Try again
              </Button>
            )}
            <Button asChild size="lg" variant="ghost">
              <Link href="/books" target="_blank">
                How this works
              </Link>
            </Button>
          </div>
        </DialogContent>
      </Dialog>
    </>
  );
}

function Result({ state }: { state: State }) {
  if (state.at === "good") return <Good checked={state.checked} />;
  const said =
    state.at === "checking"
      ? { title: "Checking on this device", text: "This takes a moment." }
      : state.at === "waiting"
        ? { title: "Not sealed yet", text: "The payment is fine. Sealing it into the record usually takes a second or two, and is taking longer now." }
        : state.at === "unreachable"
          ? { title: "Nothing checked", text: "We could not be reached. This says nothing about your payment." }
          : FAILED[state.failure];
  const Icon = state.at === "checking" ? Loader2 : AlertCircle;
  return (
    <div aria-live="polite" aria-busy={state.at === "checking"}>
      <Icon className={state.at === "checking" ? "mb-4 size-8 animate-spin motion-reduce:animate-none" : "mb-4 size-8"} />
      <DialogTitle className="font-display text-2xl leading-[1.02]">{said.title}</DialogTitle>
      <DialogDescription className="mt-2 text-pretty">{said.text}</DialogDescription>
    </div>
  );
}

function Good({ checked }: { checked: Checked }) {
  const { entries, checkpoint } = checked;
  const places = entries.map(({ index }) => count(index + 1));
  const steps: [string, React.ReactNode][] = [
    [
      "What we wrote down",
      <ul key="lines" className="space-y-1">
        {entries.map((entry) => {
          const { what, amount } = line(entry);
          return (
            <li key={entry.journal.id} className="flex flex-wrap justify-between gap-x-4">
              <span>
                {what} {entry.journal.at.toLocaleString(undefined, { dateStyle: "medium", timeStyle: "medium" })}
              </span>
              <span className="text-foreground tabular font-medium">{amount}</span>
            </li>
          );
        })}
      </ul>,
    ],
    ["It is in the sealed record", `${places.length > 1 ? `Entries ${places.join(", ")}` : `Entry ${places[0]}`} of ${count(checkpoint.size)}. Change a cent or a second and it would no longer fit.`],
    ["The record still says what it said", historyWords(checked)],
  ];
  return (
    <div aria-live="polite">
      <DialogTitle className="font-display text-2xl leading-[1.02]">It all fits</DialogTitle>
      <DialogDescription className="mt-2 text-pretty">Your device worked this out by itself. It did not take our word for it.</DialogDescription>
      <ol className="mt-6 space-y-5">
        {steps.map(([title, text], i) => (
          <li key={title} className="rise-in flex gap-3" style={{ "--i": i * 2 } as React.CSSProperties}>
            <CheckCircle2 className="mt-0.5 size-5 shrink-0" />
            <div className="min-w-0 flex-1">
              <p className="font-medium">{title}</p>
              <div className="text-muted-foreground mt-1 text-sm text-pretty">{text}</div>
            </div>
          </li>
        ))}
      </ol>
    </div>
  );
}
