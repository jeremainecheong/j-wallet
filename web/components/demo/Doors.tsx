"use client";

import Link from "next/link";
import { BigCoin } from "@/components/brand/Coin";
import { ArrowRight, Loader2 } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { DEMO_ROLES, PERSONAS } from "@/lib/demo/config";
import { StartOver } from "./StartOver";
import { useDemoLive } from "./useDemoLive";
import { useEnter } from "./useEnter";

// Three people to be. While their world is still being made, how far along it is.
export function Doors() {
  const { status, shared } = useDemoLive(null, true);
  const { enter, entering } = useEnter();
  const ready = status?.state === "ready";

  return (
    <>
      <ul className="mt-12 grid grid-cols-1 gap-4 md:mt-16 md:grid-cols-3 md:gap-5">
        {DEMO_ROLES.map((role, i) => {
          const { name, title, pitch, enter: action } = PERSONAS[role];
          return (
            <li key={role} className="rise-in" style={{ "--i": i + 2 } as React.CSSProperties}>
              <article className="ring-foil flex h-full gap-4 rounded-[2rem] bg-white/[0.045] p-5 max-[24rem]:flex-col md:flex-col md:gap-0 md:p-7">
                <BigCoin name={name} className="@container w-20 shrink-0 self-start md:mx-auto md:w-44" />
                <div className="flex min-w-0 flex-1 flex-col md:mt-8">
                  <p className="text-vault-muted text-xs font-medium tracking-widest uppercase">{title}</p>
                  <h2 className="font-display mt-1.5 text-xl leading-tight md:text-[1.55rem]">{name}</h2>
                  <p className="text-vault-muted mt-2 text-[0.95rem] text-pretty">{pitch}</p>
                  <div className="mt-auto pt-5 md:pt-7">
                    <Button
                      size="lg"
                      variant={i === 0 ? "gold" : "vault"}
                      className="md:w-full"
                      disabled={!ready || entering !== null}
                      onClick={() => void enter(role)}
                    >
                      {action} {entering === role ? <Loader2 className="animate-spin" /> : <ArrowRight />}
                    </Button>
                  </div>
                </div>
              </article>
            </li>
          );
        })}
      </ul>
      <div className="mt-10 min-h-16" aria-live="polite">
        {status?.state === "building" && <Progress percent={status.percent} step={status.step} />}
        {status?.state === "failed" && (
          <p className="text-vault-muted text-center text-sm">
            {status.step}.{" "}
            {shared ? "It tries again by itself in a minute." : <StartOver className="ml-1 align-middle underline underline-offset-4" />}
          </p>
        )}
        {ready && (
          <div className="view-in">
            <Link
              href="/demo/engine"
              className="ring-foil group mx-auto mb-8 flex max-w-2xl items-center justify-between gap-6 rounded-3xl bg-white/[0.045] px-6 py-5 text-left transition-colors hover:bg-white/8"
            >
              <span>
                <span className="font-display block text-xl text-balance">Fire 500 payments at once</span>
                <span className="text-vault-muted mt-1 block text-sm text-pretty">See how fast it goes, what happens when things break, and whether every cent is still there.</span>
              </span>
              <ArrowRight className="size-5 shrink-0 transition-transform group-hover:translate-x-1" />
            </Link>
            <div className="flex flex-wrap items-center justify-center gap-x-6 gap-y-2">
              <p className="text-vault-muted text-center text-sm">Everyone and everything here is invented. No real money moves.</p>
              <Link href="/demo/website" className="text-sm underline underline-offset-4">
                See jwallet on a shop&apos;s own website
              </Link>
              {!shared && <StartOver />}
            </div>
          </div>
        )}
      </div>
    </>
  );
}

function Progress({ percent, step }: { percent: number; step: string }) {
  return (
    <div className="view-in mx-auto max-w-md text-center">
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
