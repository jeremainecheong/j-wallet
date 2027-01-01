"use client";

import { useEffect, useRef, useState } from "react";
import { shopBits } from "@/components/rewards/ShopPanel";
import type { StoreOrder } from "@/graphql/store";
import { burst } from "@/lib/motion/burst";

const SHOWN = ["NEW", "PREPARING", "READY", "COLLECTED"];

// The bag the order goes into, with the customer's name tied to its handle. It gives a start each time something is put in,
// hops when it is ready, and is carried off when it was picked up (styles: app/motion.css, .order-bag).
export function OrderBag({ order: { state, customer, merchantName }, className }: { order: Pick<StoreOrder, "state" | "customer" | "merchantName">; className?: string }) {
  // Somebody who comes back to an old order does not see it leave again.
  const [gone] = useState(state === "COLLECTED");
  const bag = useRef<HTMLDivElement>(null);
  const was = useRef(state);
  useEffect(() => {
    if (was.current === state) return;
    was.current = state;
    if (state === "READY") burst(bag.current, shopBits(merchantName), { y: 0.3 });
  }, [state, merchantName]);
  if (gone || !SHOWN.includes(state)) return null;
  return (
    <div className={className} aria-hidden>
      <div ref={bag} className="order-bag relative" data-state={state}>
        <span className="order-bag-self block">
          {/* eslint-disable-next-line @next/next/no-img-element -- small, in its one size */}
          <img src="/art/objects/paper-bag.webp" width={495} height={708} alt="" draggable={false} className="h-auto w-full drop-shadow-[0_22px_16px_#161a1747] select-none" />
          <span className="order-bag-tag font-display">{customer.split(" ")[0]}</span>
        </span>
      </div>
    </div>
  );
}
