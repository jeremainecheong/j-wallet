"use client";

import { useEffect, useRef, useState } from "react";
import { StruckCoin } from "@/components/coin/StruckCoin";

const SHOPS = ["Marrow Street Bakery", "Northside Books", "Ash & Comb Barbers", "Fern & Field", "Pearl & Pine Tea", "Plum Harbor Ceramics", "Saltgrass Outfitters", "Quiet Hour Yoga"];

// Eight shops' coins standing side by side, each caught at another angle, drifting as the page moves. They are struck when
// the row is near, so nobody waits for them at the top of the page.
export function CoinRow() {
  const row = useRef<HTMLDivElement>(null);
  const [near, setNear] = useState(false);
  useEffect(() => {
    const watch = new IntersectionObserver(([entry]) => entry.isIntersecting && setNear(true), { rootMargin: "600px" });
    watch.observe(row.current!);
    return () => watch.disconnect();
  }, []);
  return (
    <div ref={row} aria-hidden className="coin-row flex h-44 w-max gap-6 md:h-64 md:gap-10">
      {near && SHOPS.map((name, i) => <StruckCoin key={name} name={name} size={512} turn={0.62 - i * 0.17} className="view-in size-44 md:size-64" />)}
    </div>
  );
}
