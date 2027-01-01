"use client";

import { useEffect, useRef, useState } from "react";
import { Lit } from "./Lit";

type Maps = { surface: string; depth: string };

// A Lit that waits until it is about to be seen, so a visitor who never gets there fetches nothing for it. tall: the maps of
// another cut of the picture, for where "when" is true.
export function LitNear({ tall, when = "(max-width: 47.99rem)", surface, depth, ...rest }: Omit<React.ComponentProps<typeof Lit>, "surface" | "depth"> & Maps & { tall?: Maps; when?: string }) {
  const mark = useRef<HTMLSpanElement>(null);
  const [maps, setMaps] = useState<Maps | null>(null);
  useEffect(() => {
    const here = mark.current;
    if (!here) return;
    const near = new IntersectionObserver(
      ([entry]) => {
        if (!entry.isIntersecting) return;
        near.disconnect();
        setMaps(tall && matchMedia(when).matches ? tall : { surface, depth });
      },
      { rootMargin: "300px" },
    );
    near.observe(here);
    return () => near.disconnect();
  }, [tall, when, surface, depth]);
  return (
    <>
      <span ref={mark} aria-hidden className="pointer-events-none absolute inset-0" />
      {maps && <Lit {...rest} {...maps} />}
    </>
  );
}
