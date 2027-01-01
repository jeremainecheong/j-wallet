"use client";

import Link from "next/link";
import { useState, ViewTransition } from "react";
import { Bench } from "@/components/demo/Bench";
import { Thing } from "@/components/demo/Thing";
import { ArrowRight, Loader2, RotateCcw } from "@/components/icons";
import { Page } from "@/components/motion/Page";
import { Button } from "@/components/ui/button";
import { after, type Act } from "@/lib/demo/path";
import { cn } from "@/lib/utils";

export type Told = { title: string; text: React.ReactNode };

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

// One thing to do. The words and the one button stay where they are, first asking, then telling what came of it.
export function Frame({ act, ask, button, press, going, done, again, more, children }: Props) {
  const next = after(act);
  const { title, text } = done ?? ask;
  // How often the button was pressed: the object beside the words does it too.
  const [pressed, setPressed] = useState(0);
  const words = (
    <>
      {/* It stands on the page, so a wide window has room for it and a phone does not. */}
      <span aria-hidden className="mb-4 -ml-4 block overflow-x-clip max-lg:hidden [@media(max-height:50rem)]:hidden">
        <ViewTransition name={`thing-${act}`} share="morph" default="none">
          <Thing act={act} go={pressed} className="w-64" />
        </ViewTransition>
      </span>
      <div role="status" className="lg:min-h-[17rem]">
        <div key={done ? "done" : "ask"} className="view-in">
          <h1 className="font-display text-[1.75rem] leading-[0.94] text-balance lg:text-[3.1rem]">{title}</h1>
          {going ? (
            <div className="text-muted-foreground mt-2 min-h-24 leading-6 text-pretty lg:mt-5 lg:min-h-21 lg:text-lg lg:leading-7">{going.now}</div>
          ) : (
            <p className="text-muted-foreground mt-2 min-h-24 leading-6 text-pretty lg:mt-5 lg:min-h-21 lg:text-lg lg:leading-7">{text}</p>
          )}
        </div>
      </div>
      {done ? (
        <Button asChild size="xl" className="mt-4 w-full sideways:px-3 sideways:text-base sideways:has-[>svg]:px-3 lg:mt-6">
          <Link href={next.href}>
            {next.text} <ArrowRight />
          </Link>
        </Button>
      ) : (
        <Button size="xl" variant={going?.hurry ? "outline" : "default"} className="mt-4 w-full sideways:px-3 sideways:text-base sideways:has-[>svg]:px-3 lg:mt-6" aria-disabled={(going && !going.hurry) || undefined} onClick={() => {
            if (going) return going.hurry?.();
            setPressed((times) => times + 1);
            press();
          }}>
          {going && !going.hurry && <Loader2 className="animate-spin" />}
          {going ? going.button : button}
        </Button>
      )}
      <div className="mt-2 flex h-9 items-center justify-between gap-4 text-sm big-text:h-auto big-text:flex-wrap big-text:gap-y-0 lg:mt-3">
        {done ? (
          <>
            <button type="button" onClick={again} className="text-muted-foreground hover:text-foreground inline-flex h-9 items-center gap-1.5">
              <RotateCcw className="size-4" /> Again
            </button>
            <Link href={more.href} className="text-muted-foreground hover:text-foreground inline-flex h-9 items-center underline underline-offset-4">
              {more.text}
            </Link>
          </>
        ) : (
          <Link href={next.href} className={cn("text-muted-foreground hover:text-foreground mx-auto inline-flex h-9 items-center px-3", going?.hurry && "invisible")}>
            Skip this one
          </Link>
        )}
      </div>
    </>
  );
  return (
    <Page>
      <Bench words={words} stage={`stage-${act}`}>
        {children}
      </Bench>
    </Page>
  );
}
