"use client";

import { useEffect, useRef, useState } from "react";
import { burst } from "@/lib/motion/burst";
import { calm } from "@/lib/motion/calm";
import { HIT, press, STAMP_TOOL } from "@/lib/motion/press";

// A shop's card that was just stamped, by the stamp itself: it comes down on the newest place, and the mark is there when it
// lifts (.stamp-in waits for it). A card that is full throws paper bits in the shop's colours. Without motion the mark is there.
export function Stamping({ bits, children }: { /** The card is full: the colours to celebrate it in. */ bits?: readonly string[]; children: React.ReactNode }) {
  const box = useRef<HTMLDivElement>(null);
  const tool = useRef<HTMLImageElement>(null);
  const [going, setGoing] = useState(false);
  const full = useRef(bits);

  useEffect(() => {
    let timer: ReturnType<typeof setTimeout>;
    let gone = false;
    const go = () => {
      if (gone) return;
      gone = true;
      setGoing(true);
      press(tool.current, box.current, box.current?.querySelector(".stamp-in"));
      if (full.current) timer = setTimeout(() => burst(box.current, full.current!), HIT + 120);
    };
    // The page comes up first. A stamp that does not load is not waited for.
    timer = setTimeout(go, 1500);
    void (calm() ? Promise.resolve() : (tool.current?.decode() ?? Promise.resolve()))
      .catch(() => {})
      .then(() => {
        if (gone) return;
        clearTimeout(timer);
        timer = setTimeout(go, calm() ? 0 : 420);
      });
    return () => {
      gone = true;
      clearTimeout(timer);
    };
  }, []);

  return (
    <div ref={box} data-going={going || undefined} className="stamping relative" style={{ "--stamp-delay": `${HIT}ms` } as React.CSSProperties}>
      {children}
      {/* eslint-disable-next-line @next/next/no-img-element -- small, and moved by script */}
      <img ref={tool} {...STAMP_TOOL} alt="" draggable={false} className="pointer-events-none absolute -top-16 right-0 z-10 h-auto w-28 origin-bottom opacity-0 drop-shadow-[0_16px_12px_#161a1740] select-none" />
    </div>
  );
}
