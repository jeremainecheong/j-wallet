"use client";

import Image from "next/image";
import { useRef, useState } from "react";
import { Loader2, Play } from "@/components/icons";
import { cn } from "@/lib/utils";

const FILM = "/film/every-shop.mp4";

// The launch film. Nothing of it is fetched before someone presses play; until then there is one small still. The words are
// on screen in the film itself, and the music starts with it, because pressing play is a clear yes to sound.
export function Film() {
  const video = useRef<HTMLVideoElement>(null);
  const [state, setState] = useState<"still" | "loading" | "playing" | "failed">("still");
  const covered = state !== "playing";

  // play() has to be called inside the press itself, or phones refuse the sound.
  const play = () => {
    const film = video.current;
    if (!film) return;
    setState("loading");
    if (film.error) film.load();
    film.play().then(
      () => film.focus({ preventScroll: true }),
      () => setState("failed"),
    );
  };

  return (
    <div className="relative isolate aspect-video w-full overflow-hidden rounded-2xl bg-neutral-950 shadow-[0_40px_80px_-30px_oklch(0_0_0/0.6)] ring-1 ring-black/10 md:rounded-[2rem]">
      <video
        ref={video}
        src={FILM}
        preload="none"
        playsInline
        controls={!covered}
        inert={covered}
        aria-label="The jwallet film, 42 seconds"
        onPlaying={() => setState("playing")}
        onEnded={() => setState("still")}
        onError={() => setState("failed")}
        className="size-full outline-none"
      />
      {/* A real link, so it works before the page's code has arrived. */}
      <a
        href={FILM}
        hidden={!covered}
        onClick={(event) => {
          if (event.metaKey || event.ctrlKey || event.shiftKey) return;
          event.preventDefault();
          if (state !== "loading") play();
        }}
        aria-busy={state === "loading"}
        className="group absolute inset-0 isolate rounded-[inherit] text-neutral-950 outline-none focus-visible:ring-[4px] focus-visible:ring-neutral-950 focus-visible:ring-inset"
      >
        <Image src="/film/every-shop.webp" alt="" fill priority quality={60} sizes="(min-width: 936px) 896px, 100vw" className="-z-10 object-cover" />
        <span
          className={cn(
            "absolute bottom-[6%] left-[4%] flex md:bottom-[37%] -rotate-1 items-center gap-2.5 border-2 border-neutral-950 bg-white px-4 py-2.5 text-base font-semibold tracking-tight",
            "shadow-[3px_4px_0_oklch(0_0_0/0.25)] transition-transform duration-200 group-hover:rotate-0 group-hover:scale-[1.04] group-active:scale-[0.98] motion-reduce:transition-none md:px-6 md:py-4 md:text-2xl",
          )}
        >
          {state === "loading" ? <Loader2 className="size-5 animate-spin md:size-6" /> : <Play className="size-5 md:size-6" />}
          <span aria-live="polite">{state === "failed" ? "It did not load. Try again" : "Watch the film"}</span>
          {state !== "failed" && <span className="tabular font-normal text-neutral-600">0:42</span>}
        </span>
      </a>
    </div>
  );
}
