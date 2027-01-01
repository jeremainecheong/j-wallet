"use client";

import { useEffect } from "react";
import { pressThroughSlides } from "@/lib/motion/slides";

// What answers the pointer, for the whole site from one listener (styles: app/motion.css).
//   data-tilt          leans towards the pointer while it is over it, and carries a sheen that follows
//   data-magnet        the one main button of a page: it comes up to 4 px to meet the pointer
//   class "watches"    an object that turns a little to wherever the pointer is on the page
// It only sets numbers from -1 to 1; the styles say what they do. Nothing runs without a mouse, or with reduced motion.
export function Pointer() {
  useEffect(pressThroughSlides, []);
  useEffect(() => {
    if (!matchMedia("(hover: hover) and (pointer: fine) and (prefers-reduced-motion: no-preference)").matches) return;
    const watching = document.getElementsByClassName("watches") as HTMLCollectionOf<HTMLElement>;
    let over: HTMLElement | null = null;
    let frame = 0;
    let at: PointerEvent | null = null;

    const set = (el: HTMLElement, x: number, y: number) => {
      el.style.setProperty("--px", x.toFixed(3));
      el.style.setProperty("--py", y.toFixed(3));
    };
    const leave = () => {
      if (!over) return;
      delete over.dataset.near;
      set(over, 0, 0);
      over = null;
    };
    const follow = () => {
      frame = 0;
      if (!at) return;
      const { clientX, clientY, target } = at;
      const now = target instanceof Element ? target.closest<HTMLElement>("[data-tilt], [data-magnet]") : null;
      if (now !== over) leave();
      if (now) {
        over = now;
        now.dataset.near = "";
        const box = now.getBoundingClientRect();
        set(now, clamp(((clientX - box.left) / box.width) * 2 - 1), clamp(((clientY - box.top) / box.height) * 2 - 1));
      }
      for (const each of watching) {
        const box = each.getBoundingClientRect();
        if (box.bottom < 0 || box.top > innerHeight) continue;
        set(each, clamp((clientX - box.left - box.width / 2) / (innerWidth / 2)), clamp((clientY - box.top - box.height / 2) / (innerHeight / 2)));
      }
    };
    const moved = (event: PointerEvent) => {
      if (event.pointerType === "touch") return;
      at = event;
      frame ||= requestAnimationFrame(follow);
    };
    document.addEventListener("pointermove", moved, { passive: true });
    document.documentElement.addEventListener("pointerleave", leave);
    return () => {
      cancelAnimationFrame(frame);
      document.removeEventListener("pointermove", moved);
      document.documentElement.removeEventListener("pointerleave", leave);
    };
  }, []);
  return null;
}

const clamp = (n: number) => Math.max(-1, Math.min(1, n));
