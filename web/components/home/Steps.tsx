"use client";

import Image from "next/image";
import { useEffect, useRef, useState } from "react";
import { ShopMark } from "@/components/brand/ShopMark";
import { StampCard } from "@/components/rewards/StampCard";
import { shopLook } from "@/lib/shopLook";
import { cn } from "@/lib/utils";

const SHOP = "Fern & Field";
// Where the camera stands for each step: the whole counter, the sign with the code, the phone.
const VIEWS = ["none", "translate(-31%, -17%) scale(1.62)", "translate(-4%, -13%) scale(1.66)"] as const;

// How it goes, in three steps beside one photograph. The picture stays while the steps pass, and the camera goes to what each
// one is about. Two small things of ours lie on it: the card the shop sets up, and the message its customer gets.
export function Steps({ steps, children }: { steps: readonly (readonly [string, string])[]; /** The heading. */ children: React.ReactNode }) {
  const list = useRef<HTMLOListElement>(null);
  const [at, setAt] = useState(0);

  useEffect(() => {
    const items = [...(list.current?.children ?? [])];
    const middle = new IntersectionObserver(
      (entries) => {
        for (const entry of entries) if (entry.isIntersecting) setAt(items.indexOf(entry.target));
      },
      // The one that crosses the middle of the window; lower on a phone, where the picture covers the top half.
      { rootMargin: matchMedia("(min-width: 64rem)").matches ? "-50% 0px -49.9% 0px" : "-72% 0px -27.9% 0px" },
    );
    items.forEach((item) => middle.observe(item));
    return () => middle.disconnect();
  }, []);

  const look = shopLook(SHOP);
  return (
    <div className="mx-auto grid w-full max-w-6xl gap-x-20 px-5 lg:grid-cols-[minmax(0,1fr)_minmax(0,1.02fr)]">
      <div className="lg:hidden">{children}</div>
      <div className="z-10 max-lg:-mx-5 max-lg:bg-background max-lg:px-5 max-lg:pt-8 max-lg:pb-3 max-lg:sticky max-lg:top-16 big-text:static">
        <div className="relative isolate h-[46svh] overflow-clip rounded-[1.75rem] lg:sticky lg:top-24 lg:h-[min(82svh,46rem)]" data-step={at}>
          <Image
            src="/art/photos/regular-paying.webp"
            width={1400}
            height={1747}
            sizes="(min-width: 72rem) 52rem, (min-width: 64rem) 70vw, 160vw"
            alt="A phone at a shop's counter says Paid, 8 dollars, your next visit is on us. Beside it stands a small sign with the shop's code to scan."
            className="size-full object-cover object-[50%_62%] transition-transform duration-[1100ms] ease-out-expo motion-reduce:transition-none"
            style={{ transform: VIEWS[at] }}
          />
          {/* What the shop sets up. */}
          <div
            aria-hidden
            className={cn(
              "absolute bottom-4 left-4 w-[min(19rem,78%)] origin-bottom-left rounded-[1.35rem] p-4 shadow-[0_24px_48px_-18px_#161a1799,inset_0_1px_#ffffff73] transition-[opacity,transform,rotate] duration-500 ease-out-expo motion-reduce:transition-opacity lg:bottom-7 lg:left-7 lg:p-5",
              at === 0 ? "-rotate-3" : "pointer-events-none -translate-x-[30%] -rotate-12 opacity-0",
            )}
            style={{ background: look.card, color: look.ink, "--ground": look.card } as React.CSSProperties}
          >
            <p className="flex items-center gap-2.5 font-semibold tracking-tight">
              <ShopMark name={SHOP} className="size-8" /> {SHOP}
            </p>
            <p className="font-display mt-3 text-[1.55rem] leading-[0.95]">Every 8th visit is free</p>
            <StampCard key={String(at === 0)} name={SHOP} every={8} stamps={3} className="mt-4 max-lg:hidden" />
          </div>
          {/* What the customer gets. */}
          <div
            aria-hidden
            className={cn(
              "absolute inset-x-4 top-4 flex items-center gap-3 rounded-[1.25rem] bg-[#ffffffeb] p-3.5 text-[#161a17] shadow-[0_24px_48px_-20px_#161a1799] backdrop-blur-xl transition-[opacity,transform] duration-500 ease-out-expo motion-reduce:transition-opacity lg:inset-x-7 lg:top-7",
              at === 2 ? "delay-300" : "pointer-events-none -translate-y-[140%] opacity-0",
            )}
          >
            <ShopMark name={SHOP} className="size-11" />
            <p className="leading-snug">
              <span className="block font-semibold tracking-tight">Your next visit is on us</span>
              <span className="block text-[0.95rem] text-[#59605a]">Seven stamps at {SHOP}. See you soon.</span>
            </p>
          </div>
        </div>
      </div>
      <div>
        <div className="max-lg:hidden lg:flex lg:min-h-[58svh] lg:flex-col lg:justify-center">{children}</div>
        <ol ref={list} className="lg:pb-[18svh]">
          {steps.map(([title, body], i) => (
            <li key={title} aria-current={i === at ? "step" : undefined} className="group grid min-h-[34svh] grid-cols-[3.25rem_1fr] content-center lg:min-h-[44svh] lg:grid-cols-[5.5rem_1fr]">
              <span aria-hidden className="font-display tabular text-[2.6rem] leading-none text-[#c9cfc7] transition-colors duration-500 group-aria-[current]:text-primary lg:text-[4.5rem]">
                {i + 1}
              </span>
              <div className="lg:pt-2">
                <h3 className="font-display text-muted-foreground group-aria-[current]:text-foreground text-[1.5rem] leading-[0.98] text-balance transition-colors duration-500 md:text-[1.9rem]">{title}</h3>
                <p className="text-muted-foreground mt-3 max-w-md text-lg text-pretty">{body}</p>
              </div>
            </li>
          ))}
        </ol>
      </div>
    </div>
  );
}
