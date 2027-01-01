"use client";

import { useRef, useState } from "react";
import { Loader2, Play, X } from "@/components/icons";
import { cn } from "@/lib/utils";

// Browsers keep the film for a month, so a new cut needs a new address.
const FILM = "/film/every-shop.mp4?v=own-letters";

// The launch film, one quiet link away. Nothing of it is fetched before someone presses play. The words are on screen in the
// film itself, and the music starts with it, because pressing play is a clear yes to sound.
export function Film({ className }: { className?: string }) {
  const room = useRef<HTMLDialogElement>(null);
  const video = useRef<HTMLVideoElement>(null);
  const [state, setState] = useState<"still" | "loading" | "playing" | "failed">("still");

  // play() has to be called inside the press itself, or phones refuse the sound.
  const play = () => {
    const film = video.current;
    if (!film) return;
    setState("loading");
    room.current?.showModal();
    if (film.error) film.load();
    film.currentTime = 0;
    film.play().catch(() => fail());
  };
  const fail = () => {
    setState("failed");
    room.current?.close();
  };

  return (
    <>
      {/* A real link, so it works before the page's code has arrived. */}
      <a
        href={FILM}
        onClick={(event) => {
          if (event.metaKey || event.ctrlKey || event.shiftKey) return;
          event.preventDefault();
          if (state !== "loading") play();
        }}
        aria-busy={state === "loading"}
        className={cn(
          "group cursor-play focus-visible:ring-ring/50 inline-flex min-h-11 items-center gap-3 rounded-full pr-3 text-[0.95rem] font-medium outline-none focus-visible:ring-[3px]",
          state === "playing" && "invisible",
          className,
        )}
      >
        <span className="border-foreground/20 group-hover:border-foreground grid size-9 place-items-center rounded-full border transition-colors duration-200">
          {state === "loading" ? <Loader2 className="size-4 animate-spin" /> : <Play className="size-4" />}
        </span>
        <span aria-live="polite">{state === "failed" ? "It did not load. Try again" : "Watch the film"}</span>
        {state !== "failed" && <span className="text-muted-foreground tabular font-normal">0:42</span>}
      </a>
      <dialog
        ref={room}
        aria-label="The jwallet film"
        onClose={() => {
          video.current?.pause();
          setState((now) => (now === "failed" ? now : "still"));
        }}
        onClick={(event) => event.target === event.currentTarget && event.currentTarget.close()}
        className="m-auto w-[min(72rem,100vw)] max-w-none overflow-visible bg-transparent p-4 backdrop:bg-black/85"
      >
        <button
          type="button"
          onClick={() => room.current?.close()}
          aria-label="Close the film"
          className="absolute -top-8 right-4 grid size-11 place-items-center rounded-full text-white outline-none hover:bg-white/15 focus-visible:ring-[3px] focus-visible:ring-white/60"
        >
          <X className="size-5" />
        </button>
        <video
          ref={video}
          src={FILM}
          preload="none"
          playsInline
          controls
          aria-label="The jwallet film, 42 seconds"
          onPlaying={() => setState("playing")}
          onEnded={() => room.current?.close()}
          onError={fail}
          className="aspect-video w-full rounded-xl bg-neutral-950 outline-none"
        />
      </dialog>
    </>
  );
}
