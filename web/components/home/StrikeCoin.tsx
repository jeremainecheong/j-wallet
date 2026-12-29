"use client";

import Link from "next/link";
import { useDeferredValue, useState } from "react";
import { BigCoin } from "@/components/brand/Coin";
import { ArrowRight } from "@/components/icons";
import { Tilt } from "@/components/motion/Tilt";
import { Button } from "@/components/ui/button";

const IDEAS = ["Halfmoon Records", "Osteria Lume", "Voltage Bikes"];

// Type a shop's name and its coin is struck: the engraving comes from the letters, so the same name always gives the same coin.
export function StrikeCoin() {
  const [name, setName] = useState("Halfmoon Records");
  const struck = useDeferredValue(name.trim() || "Your shop");
  return (
    <div className="bg-vault relative isolate grid items-center gap-10 overflow-hidden rounded-[2rem] px-6 py-12 md:grid-cols-2 md:gap-6 md:p-14">
      <div className="max-md:text-center">
        <h2 className="font-display text-[2.35rem] leading-[1.06] text-balance md:text-[3.3rem]">
          Every shop gets <em className="text-foil">its own coin.</em>
        </h2>
        <p className="text-vault-muted mt-5 max-w-sm text-[1.05rem] text-pretty max-md:mx-auto">
          Type your shop&apos;s name. The engraving is drawn from the letters, and your customers see it every time they pay you.
        </p>
        <label htmlFor="strike-name" className="mt-8 block text-sm font-medium">
          Shop name
        </label>
        <input
          id="strike-name"
          value={name}
          onChange={(event) => setName(event.target.value)}
          maxLength={28}
          autoComplete="off"
          spellCheck={false}
          placeholder="Your shop"
          className="font-display mt-1 w-full border-b-2 border-white/30 bg-transparent py-2 text-2xl outline-none placeholder:text-white/35 focus:border-white max-md:text-center md:max-w-sm"
        />
        <div className="mt-4 flex flex-wrap gap-2 max-md:justify-center">
          {IDEAS.map((idea) => (
            <button
              key={idea}
              type="button"
              aria-pressed={name === idea}
              onClick={() => setName(idea)}
              className="pressable h-9 rounded-full bg-white/8 px-3.5 text-sm outline-none hover:bg-white/15 focus-visible:ring-[3px] focus-visible:ring-white/50 aria-pressed:bg-white aria-pressed:text-neutral-950"
            >
              {idea}
            </button>
          ))}
        </div>
        <Button asChild size="xl" variant="gold" className="mt-9">
          <Link href="/sign-up">
            Open your shop <ArrowRight />
          </Link>
        </Button>
      </div>
      <Tilt className="relative mx-auto w-[min(100%,25rem)] rounded-full [container-type:inline-size]">
        <span key={struck} className="strike block rounded-full shadow-[0_40px_80px_-20px_oklch(0_0_0/0.9)]">
          <BigCoin name={struck} className="w-full" />
        </span>
      </Tilt>
    </div>
  );
}
