"use client";

import { getImageProps } from "next/image";
import { useEffect, useRef, useState } from "react";
import { RotateCcw } from "@/components/icons";
import { cn } from "@/lib/utils";

const TALL = "(max-aspect-ratio: 1/1)";
const ALT =
  "A burgundy leather wallet holding a jwallet card and the cards of three shops: Fern & Field, Northside Books and Ash & Comb. A phone has just scanned the code on a shop's till and says Paid, 8 dollars, your next visit is on us.";

// The moment of paying, as large as the screen: the cards rise out of the wallet, a phone scans the till, and the stamp that
// fills the card lands. It plays once, and its last frame is the still underneath, so without it (reduced motion, a browser
// that will not play) the picture is the same. The scene is design/paying.
export function PayingHero({ children }: { children: React.ReactNode }) {
  const film = useRef<HTMLVideoElement>(null);
  const [state, setState] = useState<"still" | "playing" | "over">("still");

  useEffect(() => {
    const video = film.current;
    const saving = (navigator as Navigator & { connection?: { saveData?: boolean } }).connection?.saveData;
    if (!video || saving || matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    video.src = matchMedia(TALL).matches ? "/art/home/paying-tall.mp4" : "/art/home/paying-wide.mp4";
    video.play().catch(() => {});
  }, []);

  const again = () => {
    if (!film.current) return;
    film.current.currentTime = 0;
    film.current.play().catch(() => setState("over"));
  };
  const common = { alt: ALT, sizes: "100vw", quality: 75, loading: "eager", fetchPriority: "high" } as const;
  const wide = getImageProps({ ...common, src: "/art/home/paying-wide.webp", width: 2560, height: 1600 }).props;
  const tall = getImageProps({ ...common, src: "/art/home/paying-tall.webp", width: 1170, height: 2532, sizes: "min(100vw, 40rem)" }).props;

  return (
    <section className="paying">
      <div className="paying-scene">
        <picture className={cn(state === "playing" && "opacity-0")}>
          <source media={TALL} srcSet={tall.srcSet} sizes={tall.sizes} />
          {/* eslint-disable-next-line jsx-a11y/alt-text -- its alt is in the props above */}
          <img {...wide} />
        </picture>
        <video
          ref={film}
          muted
          playsInline
          preload="none"
          aria-hidden
          tabIndex={-1}
          onPlaying={() => setState("playing")}
          onEnded={() => setState("over")}
          onError={() => setState((now) => (now === "playing" ? "over" : now))}
          className={cn(state === "playing" ? "opacity-100" : "opacity-0 transition-opacity duration-300")}
        />
      </div>
      <div className="paying-words">{children}</div>
      {state === "over" && (
        <button type="button" onClick={again} className="paying-again">
          <RotateCcw className="size-4" aria-hidden /> Play it again
        </button>
      )}
    </section>
  );
}
