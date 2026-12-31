"use client";

import Link from "next/link";
import { ArrowRight, Loader2, RotateCcw } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { after, type Act } from "@/lib/demo/path";
import { cn } from "@/lib/utils";

export type Told = { title: string; text: string };

type Props = {
  act: Act;
  /** What to do, and why. */
  ask: Told;
  /** The one thing to press. */
  button: string;
  press: () => void;
  /** While it happens: what the button says, and what is happening. Pressing then goes straight to the end, if there is a way to. */
  going?: { button: string; now: React.ReactNode; hurry?: () => void } | null;
  /** What came of it. */
  done?: Told | null;
  again: () => void;
  /** Where this stage has more to try. */
  more: { href: string; text: string };
  children: React.ReactNode;
};

// One thing to do. The words and the one button stay where they are, first asking, then telling what came of it. On a phone
// they are a card at the bottom, under the picture.
export function Frame({ act, ask, button, press, going, done, again, more, children }: Props) {
  const next = after(act);
  const { title, text } = done ?? ask;
  return (
    <main className="mx-auto grid w-full max-w-[84rem] flex-1 grid-rows-[1fr_auto] gap-x-12 px-5 pb-4 lg:grid-cols-[23rem_minmax(0,1fr)] lg:grid-rows-1 lg:items-center lg:pb-10">
      <div className="z-10 max-lg:sticky max-lg:bottom-3 max-lg:order-2 max-lg:rounded-[1.75rem] max-lg:border max-lg:border-white/14 max-lg:bg-[oklch(0.19_0_0)] max-lg:p-5 max-lg:shadow-[0_-24px_48px_-12px_oklch(0.1_0_0)]">
        <div role="status" className="lg:min-h-[17rem]">
          <div key={done ? "done" : "ask"} className="view-in">
            <h1 className="font-display text-[1.75rem] leading-[1.06] text-balance lg:text-[3.1rem]">{title}</h1>
            {going ? (
              <div className="text-vault-muted mt-2 min-h-24 leading-6 text-pretty lg:mt-5 lg:min-h-21 lg:text-lg lg:leading-7">{going.now}</div>
            ) : (
              <p className="text-vault-muted mt-2 min-h-24 leading-6 text-pretty lg:mt-5 lg:min-h-21 lg:text-lg lg:leading-7">{text}</p>
            )}
          </div>
        </div>
        {done ? (
          <Button asChild size="xl" variant="gold" className="mt-4 w-full lg:mt-6">
            <Link href={next.href}>
              {next.text} <ArrowRight />
            </Link>
          </Button>
        ) : (
          <Button size="xl" variant={going?.hurry ? "vault" : "gold"} className="mt-4 w-full lg:mt-6" aria-disabled={(going && !going.hurry) || undefined} onClick={() => (going ? going.hurry?.() : press())}>
            {going && !going.hurry && <Loader2 className="animate-spin" />}
            {going ? going.button : button}
          </Button>
        )}
        <div className="mt-2 flex h-9 items-center justify-between gap-4 text-sm lg:mt-3">
          {done ? (
            <>
              <button type="button" onClick={again} className="text-vault-muted hover:text-vault-foreground inline-flex h-9 items-center gap-1.5">
                <RotateCcw className="size-4" /> Again
              </button>
              <Link href={more.href} className="text-vault-muted hover:text-vault-foreground inline-flex h-9 items-center underline decoration-white/30 underline-offset-4">
                {more.text}
              </Link>
            </>
          ) : (
            <Link href={next.href} className={cn("text-vault-muted hover:text-vault-foreground mx-auto inline-flex h-9 items-center px-3", going && "invisible")}>
              Skip this one
            </Link>
          )}
        </div>
      </div>
      <div className="flex min-w-0 flex-col justify-center max-lg:order-1 max-lg:pb-5">{children}</div>
    </main>
  );
}
