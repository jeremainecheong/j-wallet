"use client";

import { BigCoin } from "@/components/brand/Coin";
import { ArrowRight, Loader2 } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { DEMO_ROLES, PERSONAS } from "@/lib/demo/config";
import { headline } from "@/lib/demo/feed";
import { FollowSale } from "./FollowSale";
import { usd } from "./LiveFeed";
import { StartOver } from "./StartOver";
import { useDemoLive } from "./useDemoLive";
import { useEnter } from "./useEnter";

// The tour, then three people to be. While their world is still being made, how far along it is.
export function Doors() {
  const { status, events, shared } = useDemoLive(null, true);
  const { enter, entering } = useEnter();
  const ready = status?.state === "ready";
  const latest = events[0];

  return (
    <>
      <div className="mt-8 flex min-h-24 flex-col items-center gap-4">
        {status?.state === "building" ? (
          <Progress percent={status.percent} step={status.step} />
        ) : status?.state === "failed" ? (
          <p className="text-vault-muted text-center text-sm">
            {status.step}. {shared ? "It tries again by itself in a minute." : <StartOver className="ml-1 align-middle underline underline-offset-4" />}
          </p>
        ) : (
          <>
            <FollowSale disabled={!ready} />
            <p className="text-vault-muted min-h-5 text-sm">
              {latest ? (
                <span key={latest.id} className="view-in">
                  Just now: {headline(latest, null)} <span className="tabular text-vault-foreground">{usd(latest.amount)}</span>
                </span>
              ) : (
                ready && "It takes about a minute."
              )}
            </p>
          </>
        )}
      </div>
      <h2 className="font-display mt-14 text-center text-[1.75rem] leading-tight md:mt-20 md:text-[2.15rem]">Or look around as one of them</h2>
      <ul className="mt-7 grid grid-cols-1 gap-4 md:grid-cols-3 md:gap-5">
        {DEMO_ROLES.map((role, i) => {
          const { name, title, pitch, enter: action } = PERSONAS[role];
          return (
            <li key={role} className="rise-in" style={{ "--i": i + 2 } as React.CSSProperties}>
              <article className="ring-foil flex h-full gap-4 rounded-[2rem] bg-white/[0.045] p-5 max-[24rem]:flex-col md:flex-col md:gap-0 md:p-7">
                <BigCoin name={name} className="@container w-20 shrink-0 self-start md:mx-auto md:w-40" />
                <div className="flex min-w-0 flex-1 flex-col md:mt-7">
                  <p className="text-vault-muted text-sm">{title}</p>
                  <h3 className="font-display mt-1 text-xl leading-tight md:text-[1.55rem]">{name}</h3>
                  <p className="text-vault-muted mt-2 text-[0.95rem] text-pretty">{pitch}</p>
                  <div className="mt-auto pt-5 md:pt-7">
                    <Button size="lg" variant="vault" className="md:w-full" disabled={!ready || entering !== null} onClick={() => void enter(role)}>
                      {action} {entering === role ? <Loader2 className="animate-spin" /> : <ArrowRight />}
                    </Button>
                  </div>
                </div>
              </article>
            </li>
          );
        })}
      </ul>
      {ready && !shared && (
        <p className="mt-6 text-center">
          <StartOver />
        </p>
      )}
    </>
  );
}

function Progress({ percent, step }: { percent: number; step: string }) {
  return (
    <div className="view-in mx-auto w-full max-w-md text-center">
      <div
        role="progressbar"
        aria-label="Preparing the demo"
        aria-valuenow={percent}
        aria-valuemin={0}
        aria-valuemax={100}
        className="h-1 overflow-hidden rounded-full bg-white/12"
      >
        <div className="bg-gold h-full origin-left transition-transform duration-1000 ease-out" style={{ transform: `scaleX(${percent / 100})` }} />
      </div>
      <p className="mt-4 text-sm">
        {step} <span className="tabular text-vault-muted">{percent}%</span>
      </p>
      <p className="text-vault-muted mt-1 text-sm">Six months of customers are passing through. It takes a few minutes, once.</p>
    </div>
  );
}
