"use client";

import { useEffect, useRef } from "react";
import { LitNear } from "@/components/motion/LitNear";
import { calm } from "@/lib/motion/calm";

// An empty wallet, for a page that is not there, and what lives in empty wallets. The leather has the light that follows the
// pointer, and a moth goes to the light: it climbs out of the pocket, and then flies to wherever the light has come to rest.
export function EmptyPocket() {
  const scene = useRef<HTMLDivElement>(null);
  const moth = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const box = scene.current;
    const it = moth.current;
    if (!box || !it || calm()) return;
    // Down between the two leathers, where nobody sees it.
    let here = { x: 0.5, y: 0.52 };
    let wanted = here;
    let flying: Animation | null = null;
    let left = false;

    const fly = (to: { x: number; y: number }) => {
      const { width, height } = box.getBoundingClientRect();
      const from = here;
      const [dx, dy] = [(to.x - from.x) * width, (to.y - from.y) * height];
      const far = Math.hypot(dx, dy);
      // Never straight: an arc to one side, and a flutter on top of it.
      const side = (dx > 0 ? -1 : 1) * Math.min(90, 24 + far * 0.3);
      const steps = 22;
      const frames = Array.from({ length: steps + 1 }, (_, i) => {
        const t = i / steps;
        const go = t * t * (3 - 2 * t);
        const off = Math.sin(Math.PI * t) * side + Math.sin(t * 19) * 7 * Math.sin(Math.PI * t);
        const x = (from.x * width) + dx * go + (-dy / (far || 1)) * off;
        const y = (from.y * height) + dy * go + (dx / (far || 1)) * off - Math.sin(Math.PI * t) * 26;
        return { translate: `${x.toFixed(1)}px ${y.toFixed(1)}px`, rotate: `${(Math.sin(Math.PI * t) * (dx > 0 ? 28 : -28) + Math.sin(t * 16) * 9 * (1 - t)).toFixed(1)}deg` };
      });
      it.dataset.flying = "";
      flying = it.animate(frames, { duration: Math.min(1900, 620 + far * 4), fill: "forwards" });
      flying.finished
        .then(() => {
          if (left) return;
          here = to;
          flying = null;
          delete it.dataset.flying;
          if (!("out" in it.dataset)) {
            it.dataset.out = "";
            wanted = { x: 0.73, y: 0.52 };
          }
          // The light went on while it was in the air.
          if (Math.hypot((wanted.x - here.x) * width, (wanted.y - here.y) * height) > 50) fly(wanted);
        })
        .catch(() => {});
    };
    const light = (event: PointerEvent) => {
      const { left: x, top: y, width, height } = box.getBoundingClientRect();
      const at = { x: (event.clientX - x) / width, y: (event.clientY - y) / height };
      if (at.x < 0 || at.x > 1 || at.y < 0 || at.y > 1) return;
      // Beside it, not on it: it would sit under the pointer.
      wanted = { x: Math.min(0.9, Math.max(0.1, at.x + (at.x > here.x ? -0.07 : 0.07))), y: Math.min(0.92, Math.max(0.08, at.y - 0.06)) };
      if (!flying && Math.hypot((wanted.x - here.x) * width, (wanted.y - here.y) * height) > 70) fly(wanted);
    };
    const start = setTimeout(() => {
      wanted = { x: 0.4, y: 0.1 };
      fly(wanted);
      box.addEventListener("pointermove", light, { passive: true });
      box.addEventListener("pointerdown", light, { passive: true });
    }, 1100);
    return () => {
      left = true;
      clearTimeout(start);
      flying?.cancel();
      box.removeEventListener("pointermove", light);
      box.removeEventListener("pointerdown", light);
    };
  }, []);

  return (
    // The box gives the size: everything in the leather is a share of its width.
    <div aria-hidden className="rise-in mx-auto mb-9 w-full max-w-[17rem] md:max-w-[22rem] sideways:mx-0 sideways:mb-0 sideways:w-60 sideways:shrink-0">
      <div className="leather">
        <div ref={scene} className="relative pt-[30cqw]">
          <span className="leather-back" />
          <div ref={moth} className="moth">
            <Moth />
          </div>
          <div className="leather-front">
            <LitNear className="-z-1" picture="/art/wallet/leather-front.webp" surface="/art/wallet/leather-front-surface.webp" depth="/art/wallet/leather-front-depth.webp" fit={{ fit: "fill" }} reach={0.5} />
          </div>
        </div>
      </div>
    </div>
  );
}

// Seen from above, one side drawn and mirrored.
function Moth() {
  const wings = (
    <>
      <path d="M52 40c9-1 24 1 33 8 5 5 4 17-3 21-8 4-22-3-30-13z" fill="#a9b6a2" />
      <path d="M84 52c2 5 1 11-4 14M76 48c3 5 2 11-2 15" stroke="#7d8b76" strokeWidth="1.6" fill="none" />
      <path d="M52 34C62 20 84 8 104 7c4 0 5 3 4 7-3 14-14 30-30 34-9 2-20 0-26-5z" fill="#e3e7de" />
      <path d="M103 12c-4 12-13 25-27 31M95 11c-4 11-12 22-25 29" stroke="#8f9d86" strokeWidth="1.8" fill="none" strokeLinecap="round" />
      <path d="M52 34C60 24 71 15 84 11" stroke="#8f9d86" strokeWidth="2.2" fill="none" strokeLinecap="round" />
      <circle cx="82" cy="26" r="5" fill="#1f2e4a" />
      <circle cx="82" cy="26" r="2.1" fill="#f7e8ae" />
    </>
  );
  return (
    <svg viewBox="0 0 104 84" className="block w-full overflow-visible">
      <g transform="translate(2 0)">
        <g className="moth-wing">{wings}</g>
        <g transform="translate(100 0) scale(-1 1)">
          <g className="moth-wing">{wings}</g>
        </g>
        <path d="M47 24c-3-8-9-13-15-15M53 24c3-8 9-13 15-15" stroke="#3d453f" strokeWidth="1.5" fill="none" strokeLinecap="round" />
        <ellipse cx="50" cy="46" rx="5.2" ry="20" fill="#59605a" />
        <path d="M45.4 46h9.2M45.2 52h9.6M46 58h8" stroke="#8f9d86" strokeWidth="1.6" />
        <ellipse cx="50" cy="31" rx="6.4" ry="8.4" fill="#737c72" />
        <circle cx="50" cy="23" r="3.6" fill="#3d453f" />
      </g>
    </svg>
  );
}
