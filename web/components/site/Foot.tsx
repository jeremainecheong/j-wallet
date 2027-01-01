"use client";

import { useRef } from "react";
import { LitNear } from "@/components/motion/LitNear";

const TALL = "(max-width: 47.99rem)";
const WIDE = { surface: "/art/foot/foot-wide-surface.webp", depth: "/art/foot/foot-wide-depth.webp" };
const NARROW = { surface: "/art/foot/foot-tall-surface.webp", depth: "/art/foot/foot-tall-depth.webp" };

// The end of every public page: the whole page stands in a wallet. The pocket comes up as you reach it, with the logo pressed
// into the leather and a light that follows the pointer over both (design/paying/foot.py).
export function Foot() {
  const picture = useRef<HTMLImageElement>(null);
  return (
    <div aria-hidden className="foot relative overflow-clip print:hidden">
      <div className="foot-leather relative">
        <picture>
          <source media={TALL} srcSet="/art/foot/foot-tall.webp" width={1170} height={640} />
          {/* eslint-disable-next-line @next/next/no-img-element -- two cuts of one picture, already as small as they get */}
          <img ref={picture} src="/art/foot/foot-wide.webp" width={2400} height={760} alt="" loading="lazy" decoding="async" className="block h-auto w-full select-none" />
        </picture>
        <LitNear picture={() => picture.current} {...WIDE} tall={NARROW} when={TALL} fit={{ fit: "fill" }} reach={0.24} />
      </div>
    </div>
  );
}
