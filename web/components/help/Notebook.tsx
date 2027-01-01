"use client";

import { useEffect, useRef, useState } from "react";
import type { Entry } from "@/lib/help/search";
import { calm } from "@/lib/motion/calm";
import { cn } from "@/lib/utils";

const PAGE = "absolute top-[calc(452*var(--dot))] h-[calc(440*var(--dot))] text-[calc(var(--ink)*var(--dot))] leading-(--line) [--line:round(calc(var(--rule)*var(--dot)),1px)]";

// The notebook and the phone in the photograph on the help page. What was found is listed on the left page with the marker on
// the best one, and the right page has its answer. Until somebody types, the marker goes down the questions asked most.
export function Notebook({ found, asked }: { found: Entry[]; /** Somebody typed. */ asked: boolean }) {
  const book = useRef<HTMLDivElement>(null);
  const [turn, setTurn] = useState(0);
  useEffect(() => {
    const here = book.current;
    if (!here || asked || calm()) return;
    let timer = 0;
    const seen = new IntersectionObserver(([entry]) => {
      clearInterval(timer);
      if (entry.isIntersecting) timer = window.setInterval(() => document.hidden || setTurn((now) => now + 1), 4200);
    });
    seen.observe(here);
    return () => {
      seen.disconnect();
      clearInterval(timer);
    };
  }, [asked]);

  const rows = found.slice(0, 4);
  const marked = rows[asked ? 0 : turn % rows.length];
  return (
    <div ref={book} className="absolute inset-0 [--ink:21] [--rule:33] max-md:[--ink:27] max-md:[--rule:37]">
      <ul className={cn(PAGE, "ruled left-[calc(1050*var(--dot))] w-[calc(272*var(--dot))] font-medium")}>
        {rows.length > 0 ? (
          rows.map((one) => (
            <li key={one.slug} className="mb-(--line) max-md:last:hidden">
              <span className="marker" data-on={one === marked || undefined}>
                {one.title}
              </span>
            </li>
          ))
        ) : (
          <li>We have not written about that yet.</li>
        )}
      </ul>
      {marked && (
        <div key={marked.slug} className={cn(PAGE, "ruled left-[calc(1374*var(--dot))] w-[calc(288*var(--dot))]")}>
          <div className="penned">
            <p className="font-display text-[1.5em] leading-(--line) text-pretty">{marked.title}</p>
            <p className="mt-(--line) text-pretty">{marked.summary}</p>
          </div>
        </div>
      )}
      {/* The phone beside it has the app open. Its screen is white and its frame black in the photograph, so what is laid on
          it takes the screen's shape by itself. */}
      {/* eslint-disable-next-line @next/next/no-img-element -- small, and placed on the photograph to the pixel */}
      <img
        src="/art/help/phone.webp"
        width={394}
        height={850}
        alt=""
        loading="lazy"
        className="absolute top-[calc(451*var(--dot))] left-[calc(1774*var(--dot))] h-[calc(429*var(--dot))] w-[calc(200*var(--dot))] origin-top-left skew-x-[0.5deg] max-md:hidden"
      />
    </div>
  );
}

