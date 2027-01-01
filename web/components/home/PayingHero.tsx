"use client";

import { getImageProps } from "next/image";
import { useEffect, useRef, useState } from "react";
import { RotateCcw } from "@/components/icons";
import { Lit } from "@/components/motion/Lit";
import { cn } from "@/lib/utils";

const TALL = "(max-aspect-ratio: 1/1) and (max-width: 640px)";
const ALT =
  "A sage green leather wallet holding a jwallet card and the cards of three shops: Fern & Field, Northside Books and Ash & Comb. A phone has just scanned the code on a shop's till and says Paid, 8 dollars, your next visit is on us.";

// The moment of paying, as large as the screen: the cards rise out of the wallet, a phone scans the till, and the stamp that
// fills the card lands. It plays once over the still, which is its last frame, so without it (reduced motion, a browser that
// will not play) the picture is the same. The still is never hidden: it is what makes the page count as shown. The scene is design/paying.
export function PayingHero({ children }: { children: React.ReactNode }) {
  const film = useRef<HTMLVideoElement>(null);
  const still = useRef<HTMLImageElement>(null);
  const [tallScreen, setTallScreen] = useState(false);
  const [state, setState] = useState<"still" | "playing" | "over">("still");

  useEffect(() => {
    const video = film.current;
    const saving = (navigator as Navigator & { connection?: { saveData?: boolean } }).connection?.saveData;
    if (!video || saving || matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    const isTall = matchMedia(TALL).matches;
    setTallScreen(isTall);
    video.src = isTall ? "/art/home/hero-tall.mp4" : "/art/home/hero-wide.mp4";
    video.play().catch(() => {});
  }, []);

  const again = () => {
    if (!film.current) return;
    film.current.currentTime = 0;
    film.current.play().catch(() => setState("over"));
  };
  const common = { alt: ALT, sizes: "(max-aspect-ratio: 1/1) 120vw, 100vw", quality: 75, loading: "eager", fetchPriority: "high" } as const;
  const wide = getImageProps({ ...common, src: "/art/home/hero-wide.webp", width: 2560, height: 1600 }).props;
  const tall = getImageProps({ ...common, src: "/art/home/hero-tall.webp", width: 1170, height: 2532, sizes: "100vw" }).props;

  return (
    <section className="paying">
      <div className="paying-scene">
        <picture>
          <source media={TALL} srcSet={tall.srcSet} sizes={tall.sizes} />
          {/* eslint-disable-next-line jsx-a11y/alt-text -- its alt is in the props above */}
          <img ref={still} {...wide} />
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
        {state === "over" && (
          <Lit
            key={String(tallScreen)}
            picture={() => still.current}
            surface={`/art/home/hero-${tallScreen ? "tall" : "wide"}-surface.webp`}
            depth={`/art/home/hero-${tallScreen ? "tall" : "wide"}-depth.webp`}
            fit={tallScreen ? { fit: "cover", x: 0.5, y: 1 } : { fit: "cover", x: 1, y: 0.2 }}
          />
        )}
      </div>
      <div className="paying-words">{children}</div>
      {state === "over" && (
        <button type="button" onClick={again} className="paying-again pressable">
          <RotateCcw className="size-4" aria-hidden /> Replay the payment
        </button>
      )}
    </section>
  );
}
