"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { usd } from "@/components/demo/LiveFeed";
import { ArrowRight, Loader2, Play } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { over, right, TROUBLES, type Burst, type Hall, type Trouble } from "@/lib/demo/burst";
import { cn } from "@/lib/utils";
import { Books } from "./Books";
import { Ring } from "./Ring";
import { Tracks } from "./Tracks";
import { useBursts, type No } from "./useBursts";

const count = (n: number) => n.toLocaleString("en-US");
const ms = (n: number | null) => (n === null ? "–" : `${Math.round(n)} ms`);

const TROUBLE: Record<Trouble, { title: string; text: string }> = {
  none: { title: "Nothing", text: "Small payments between twelve people, as fast as it will go." },
  lost: { title: "Answers get lost", text: "One in four is never heard back from, so it is sent again. Some twice at once." },
  rush: { title: "Everybody pays one person", text: "Every payment wants the same balance at the same moment." },
  broke: { title: "People overspend", text: "Up to $90 at a time, out of wallets with about $100." },
};

// Before the first answer from the server.
export const NAMES = ["Amara Voss", "Bruno Tamm", "Celeste Oduya", "Dario Finch", "Esme Larkin", "Farid Noor", "Greta Solberg", "Hiro Castell", "Isla Renner", "Jonas Wilde", "Kiri Matai", "Lior Penn"];

export function Engine() {
  const { hall, burst, no, firing, mine, fire } = useBursts();
  const [size, setSize] = useState(500);
  const [trouble, setTrouble] = useState<Trouble>("none");
  const running = burst !== null && !over(burst);
  const busy = firing || running || no?.why === "building" || (hall !== null && !hall.ready);

  return (
    <>
      <section className="mx-auto grid max-w-7xl items-center gap-x-10 gap-y-8 px-5 pt-4 pb-16 lg:grid-cols-[25rem_1fr] lg:pt-2">
        <div className="max-lg:contents">
          <div className="max-lg:order-1">
            <h1 className="font-display rise-in text-[2.6rem] leading-[1.04] text-balance md:text-[3.5rem]">
              Push it. <em className="text-foil">The total holds.</em>
            </h1>
            <p className="text-vault-muted rise-in mt-5 max-w-md text-lg text-pretty" style={{ "--i": 1 } as React.CSSProperties}>
              Twelve people have {usd(hall?.total ?? 1200_00)} between them. Fire hundreds of payments at once, make things go wrong, and see whether a single cent goes missing.
            </p>
          </div>
          <form
            className="rise-in max-lg:order-3 lg:mt-8"
            style={{ "--i": 2 } as React.CSSProperties}
            onSubmit={(event) => {
              event.preventDefault();
              if (!busy) void fire(size, trouble);
            }}
          >
            <fieldset>
              <legend className="text-vault-muted text-sm">Payments</legend>
              <div className="mt-2 grid grid-cols-3 gap-1 rounded-full bg-white/8 p-1">
                {(hall?.sizes ?? [100, 250, 500]).map((n) => (
                  <label key={n} className="has-checked:bg-gold has-checked:text-gold-foreground has-focus-visible:ring-gold/60 tabular grid h-10 cursor-pointer place-items-center rounded-full font-medium transition-colors has-focus-visible:ring-[3px]">
                    <input type="radio" name="size" value={n} checked={size === n} onChange={() => setSize(n)} className="sr-only" />
                    {n}
                  </label>
                ))}
              </div>
            </fieldset>
            <fieldset className="mt-5">
              <legend className="text-vault-muted text-sm">What goes wrong</legend>
              <div className="mt-2 divide-y divide-white/10 border-y border-white/10">
                {TROUBLES.map((kind) => (
                  <label key={kind} className="group has-focus-visible:ring-gold/60 flex cursor-pointer gap-3 rounded-sm py-3 has-focus-visible:ring-[3px]">
                    <input type="radio" name="trouble" value={kind} checked={trouble === kind} onChange={() => setTrouble(kind)} className="sr-only" />
                    <span aria-hidden className="group-has-checked:border-gold mt-1 grid size-4 shrink-0 place-items-center rounded-full border border-white/40">
                      <span className="bg-gold size-2 scale-0 rounded-full transition-transform group-has-checked:scale-100" />
                    </span>
                    <span>
                      <span className="block font-medium">{TROUBLE[kind].title}</span>
                      <span className="text-vault-muted hidden text-sm text-pretty group-has-checked:block">{TROUBLE[kind].text}</span>
                    </span>
                  </label>
                ))}
              </div>
            </fieldset>
            <Button type="submit" size="xl" variant="gold" className="mt-6 w-full" aria-disabled={busy || undefined} disabled={hall === null && no === null}>
              {busy ? <Loader2 className="animate-spin" /> : <Play />}
              {running ? "Payments are running" : `Fire ${size} payments`}
            </Button>
            <div className="mt-3 min-h-10 text-sm" role="status">
              <Say no={no} burst={burst} mine={mine} />
            </div>
          </form>
        </div>
        <div className="rise-in max-lg:order-2 max-lg:-mx-3" style={{ "--i": 1 } as React.CSSProperties}>
          <Ring names={hall?.people ?? NAMES} burst={burst} total={hall?.total ?? 1200_00} />
        </div>
      </section>

      <section aria-labelledby="speed" className="mx-auto max-w-7xl px-5 pb-20 md:pb-28">
        <div className="ring-foil grid gap-x-16 gap-y-10 rounded-[2rem] bg-white/[0.045] p-6 md:p-10 lg:grid-cols-[1fr_1.5fr]">
          <Speed burst={burst} />
          {burst ? <Tracks burst={burst} /> : <div className="h-[23rem]" />}
        </div>
      </section>

      <section aria-labelledby="books" className="mx-auto grid max-w-7xl gap-x-16 gap-y-8 px-5 pb-20 md:pb-28 lg:grid-cols-[1fr_1.5fr]">
        <div>
          <h2 id="books" className="font-display text-[2rem] leading-[1.08] text-balance md:text-[2.75rem]">Then we count it</h2>
          <p className="text-vault-muted mt-4 max-w-md text-lg text-pretty">
            When the last payment lands, five questions go to the database. They take nothing for granted: not our balances, not our log, only the answers people were given.
          </p>
          {hall && <SoFar hall={hall} />}
        </div>
        <div aria-busy={hall === null && no === null}>
          <Books burst={burst} />
        </div>
      </section>

      <section aria-labelledby="story" className="mx-auto grid max-w-7xl gap-x-16 gap-y-8 px-5 pb-24 md:pb-32 lg:grid-cols-[1fr_1.5fr]">
        <div>
          <h2 id="story" className="font-display text-[2rem] leading-[1.08] text-balance md:text-[2.75rem]">One line tells it all</h2>
          <p className="text-vault-muted mt-4 max-w-md text-lg text-pretty">
            A burst leaves a single line in the log with everything worth knowing about it, so nobody has to dig through thousands. The idea is from{" "}
            <a href="https://stripe.com/blog/canonical-log-lines" target="_blank" rel="noreferrer" className="text-vault-foreground underline underline-offset-4">
              Fast and flexible observability with canonical log lines
            </a>{" "}
            by Brandur Leach, Stripe.
          </p>
          <Button asChild variant="vault" size="lg" className="mt-7">
            <Link href="/engineering">
              How it stays right
              <ArrowRight />
            </Link>
          </Button>
        </div>
        <p tabIndex={0} role="group" aria-label="The burst’s log line" className="text-vault-muted max-h-64 min-h-28 self-start overflow-y-auto border-y border-white/12 py-5 font-mono text-sm leading-relaxed break-words outline-none focus-visible:ring-2 focus-visible:ring-white/50">
          {burst?.line ?? "It is written when the last payment lands."}
        </p>
      </section>
    </>
  );
}

function Speed({ burst }: { burst: Burst | null }) {
  const figures = burst?.figures;
  const facts: [string, string][] = figures
    ? [
        ["Half are done within", ms(figures.median)],
        ["99 in 100 within", ms(figures.p99)],
        ["Slowest", ms(figures.slowest)],
        ["Requests sent", count(figures.sent)],
        ["Money moved", usd(figures.moved)],
        ...(figures.declined > 0 ? ([["Turned away, not enough money", count(figures.declined)]] as [string, string][]) : []),
      ]
    : [];
  return (
    <div>
      <h2 id="speed" className="text-vault-muted text-sm">Payments a second, on this server</h2>
      <p className="font-display tabular mt-2 text-[5rem] leading-[0.9] md:text-[7rem]">{figures ? Math.round(figures.per_second) : "–"}</p>
      <p className="text-vault-muted mt-4">
        {burst ? `${count(burst.figures.paid)} of ${count(burst.size)} paid in ${(burst.elapsed / 1000).toFixed(1)} seconds` : "Waiting for the first burst"}
      </p>
      <dl className="mt-7 border-t border-white/12">
        {facts.map(([label, value]) => (
          <div key={label} className="flex justify-between gap-4 border-b border-white/12 py-2.5">
            <dt className="text-vault-muted">{label}</dt>
            <dd className="tabular font-medium">{value}</dd>
          </div>
        ))}
      </dl>
      <p className="text-vault-muted mt-5 text-sm text-pretty">
        Every payment runs the code a real one does: limits, fraud check, ledger, saved to disk. It runs beside the app instead of in it, so nobody waits in line behind you, and these times leave out the trip over the network.
      </p>
    </div>
  );
}

function SoFar({ hall }: { hall: Hall }) {
  const { bursts, payments, right: fine } = hall.so_far;
  if (bursts === 0) return null;
  return (
    <p className="mt-8 max-w-md border-l border-white/30 pl-4 text-pretty">
      Since this world began, the same {usd(hall.total)} has changed hands <strong className="tabular font-semibold">{count(payments)}</strong> times in{" "}
      <strong className="tabular font-semibold">{count(bursts)}</strong> {bursts === 1 ? "burst" : "bursts"}. The books were right after{" "}
      <strong className="tabular font-semibold">{fine === bursts ? (bursts === 1 ? "it" : "every one") : `${count(fine)} of them`}</strong>.
    </p>
  );
}

// One line under the button: why not, or what is on screen.
function Say({ no, burst, mine }: { no: No | null; burst: Burst | null; mine: string | null }) {
  const [now, setNow] = useState(0);
  const until = no?.until ?? 0;
  useEffect(() => {
    if (!until) return;
    const tick = () => setNow(Date.now());
    const first = window.setTimeout(tick);
    const timer = window.setInterval(tick, 1000);
    return () => {
      window.clearTimeout(first);
      window.clearInterval(timer);
    };
  }, [until]);
  const wait = now === 0 ? null : Math.ceil((until - now) / 1000);

  if (no && (wait === null || wait > 0 || !until)) {
    const soon = wait === null || wait <= 0 ? "in a moment" : wait > 90 ? `in ${Math.ceil(wait / 60)} minutes` : `in ${wait} seconds`;
    const text = {
      busy: "Somebody else fired just before you. This is theirs, and you are next.",
      visitor: `You have had a few. The next one is ready ${soon}.`,
      everybody: `Many people are trying this today, and the server is small. It can take another ${soon}.`,
      building: "The demo is being set up. This takes a few minutes, then the first burst fires by itself.",
      unavailable: "The server did not answer. We keep trying.",
    }[no.why];
    return <p className={cn("text-pretty", no.why === "unavailable" && "text-warning")}>{text}</p>;
  }
  if (!burst) return null;
  const whose = burst.id === mine ? "Your" : burst.fired_by === "server" ? "The server’s own first" : "Another visitor’s";
  if (!over(burst)) return <p className="text-vault-muted">{whose} burst is running.</p>;
  if (burst.state === "failed") return <p className="text-vault-muted">{whose} burst broke off. Nothing is lost: try another.</p>;
  return (
    <p className="text-vault-muted text-pretty">
      {whose} burst of {burst.size}. {burst.trouble !== "none" && `${TROUBLE[burst.trouble].title}. `}
      {right(burst) ? "All five checks came out right." : "Not every check came out right. Look below."}
    </p>
  );
}
