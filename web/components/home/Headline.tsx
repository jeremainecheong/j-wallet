"use client";

import { Fragment, useEffect, useRef } from "react";
import { calm } from "@/lib/motion/calm";

// A headline whose letters open up where the pointer passes: the display face can change its width and weight, so each letter
// takes both from how near the pointer is (--near, 0 to 1; styles in globals.css, .letters). It arrives narrow and spreads to
// its width, letter by letter. A screen reader and a search engine get it as one plain sentence.
export function Headline({ lines }: { lines: readonly string[] }) {
  const title = useRef<HTMLHeadingElement>(null);

  useEffect(() => {
    const here = title.current;
    if (!here || calm() || !matchMedia("(hover: hover) and (pointer: fine)").matches) return;
    const letters = [...here.querySelectorAll<HTMLElement>("[data-letter]")];
    let frame = 0;
    let x = 0;
    let y = 0;
    let lit = false;
    const spread = () => {
      frame = 0;
      const box = here.getBoundingClientRect();
      const reach = parseFloat(getComputedStyle(here).fontSize) * 2.1;
      const close = x > box.left - reach && x < box.right + reach && y > box.top - reach && y < box.bottom + reach;
      if (!close && !lit) return;
      lit = close;
      const places = letters.map((letter) => letter.getBoundingClientRect());
      letters.forEach((letter, i) => {
        const at = places[i];
        const far = Math.hypot(x - at.left - at.width / 2, y - at.top - at.height / 2) / reach;
        letter.style.setProperty("--near", close ? Math.max(0, 1 - far * far).toFixed(2) : "0");
      });
    };
    const moved = (event: PointerEvent) => {
      ({ clientX: x, clientY: y } = event);
      frame ||= requestAnimationFrame(spread);
    };
    addEventListener("pointermove", moved, { passive: true });
    return () => {
      cancelAnimationFrame(frame);
      removeEventListener("pointermove", moved);
    };
  }, []);

  let place = 0;
  return (
    <h1 ref={title} className="letters">
      <span className="sr-only">{lines.join(" ")}</span>
      {lines.map((line) => (
        <span key={line} aria-hidden className="letters-line">
          {line.split(" ").map((word, w) => (
            <Fragment key={w}>
              {w > 0 && " "}
              <span className="inline-block whitespace-nowrap">
                {[...word].map((letter, i) => (
                  <span key={i} data-letter style={{ "--i": place++ } as React.CSSProperties}>
                    {letter}
                  </span>
                ))}
              </span>
            </Fragment>
          ))}
        </span>
      ))}
    </h1>
  );
}
