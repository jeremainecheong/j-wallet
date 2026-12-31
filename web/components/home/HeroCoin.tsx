"use client";

import { useDeferredValue, useState } from "react";
import { LiveCoin } from "@/components/coin/LiveCoin";

const SHOPS = ["Fern & Field", "Ash & Comb Barbers", "Northside Books"] as const;

// The page's one picture: a real-looking coin that turns from shop to shop, and is struck with yours as you type its name.
export function HeroCoin() {
  const [name, setName] = useState("");
  const struck = useDeferredValue(name.trim());
  return (
    <div className="mx-auto w-full max-w-[35rem]">
      <LiveCoin names={SHOPS} name={struck} className="w-full" />
      <div className="mx-auto mt-2 max-w-[19rem] text-center">
        <label htmlFor="shop-name" className="text-muted-foreground text-sm">
          Type your shop&apos;s name to see its stamp
        </label>
        <input
          id="shop-name"
          value={name}
          onChange={(event) => setName(event.target.value)}
          maxLength={28}
          autoComplete="off"
          spellCheck={false}
          placeholder="Your shop"
          className="border-foreground/20 placeholder:text-muted-foreground/60 focus:border-foreground mt-1 h-12 w-full border-b bg-transparent text-center text-xl font-semibold tracking-tight outline-none transition-colors duration-200"
        />
      </div>
    </div>
  );
}
